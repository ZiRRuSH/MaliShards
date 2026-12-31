-- Constants
local addonName, ns = ...
local lite = ns.lite
local input = ns.input
local SHARD_ID = 6265
local MACRO_ICON = 136163
local MACRO_BODY = "/click MaliShardsDeleteButton"
local BLOCK_ALERT = 5
local ALERT_GAP = 300
local LOG_SIZE = 20
local db, panel, keepInput, minimapButton, syncSwitches
local view = {}
ns.modules = {}

-- Shards deleted that the bags don't show yet. WoW reports bag changes a moment after a
-- delete, so without this, fast inputs would see the old count and trim past the keep amount.
-- It only drops by as many shards as really disappeared, and clears after a few seconds
-- with no change, so a delete the bags never show can't hold trimming up.
local pending, lastTrim = 0, 0
local shardCount = 0

-- Passive trims blocked in a row. Another addon can spend an input first, so a block
-- never switches trimming off; a long streak only earns a warning.
local blockStreak, lastAlert = 0, nil

-- Messages. In chat it's mShards: a lilac m, then the name in our window violet.
local PREFIX = "|cffd6cdf2m|r|cffb06cffShards:|r "

local function Message(text)
    print(PREFIX .. text)
end

ns.Message = Message

-- Shared helpers for the Soulstone, summon and buff parts.
function ns.IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

-- Some reads are refused outright in combat on Forever, with an error instead of a hidden
-- value. Ask makes the call safely; a refused read gives nothing back, like a hidden one.
local function Answer(ok, ...)
    if ok then
        return ...
    end
end

function ns.Ask(fn, ...)
    if fn then
        return Answer(pcall(fn, ...))
    end
end

-- A yes/no answer from the game, or nil when it's hidden from addons.
function ns.Bool(value)
    if ns.IsSecret(value) then
        return nil
    end

    return value and true or false
end

-- Names on Forever are "First Last", and UnitName gives the two parts separately.
function ns.FullName(unit)
    local first, last = UnitName(unit)

    if ns.IsSecret(first) or ns.IsSecret(last) or type(first) ~= "string" then
        return nil
    end

    if type(last) == "string" and last ~= "" then
        return first .. " " .. last
    end

    return first
end

function ns.SameName(a, b)
    return type(a) == "string" and type(b) == "string" and a:lower() == b:lower()
end

-- Secure buttons act on the press or the release, whichever the game's
-- "ActionButtonUseKeyDown" setting says, the same way MaliFishing's cast button does.
-- withRight also takes right-clicks, for rows that do something else with them.
function ns.SecureClicks(button, withRight)
    local down = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
    local left = down and "LeftButtonDown" or "LeftButtonUp"

    if withRight then
        button:RegisterForClicks(left, "RightButtonUp")
    else
        button:RegisterForClicks(left)
    end
end

-- A thin scroll bar on a list's right edge: a faint track, and a violet thumb sized to how much
-- of the list shows. It sits on a plain frame of its own, so it can move in a fight.
function ns.ScrollBar(parent, top, bottom)
    local colors = lite.colors
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetPoint("TOPRIGHT", -5, top)
    bar:SetPoint("BOTTOMRIGHT", -5, bottom)
    bar:SetWidth(3)
    bar.track = bar:CreateTexture(nil, "ARTWORK")
    bar.track:SetAllPoints()
    bar.track:SetColorTexture(colors.border[1], colors.border[2], colors.border[3], 0.6)
    bar.thumb = bar:CreateTexture(nil, "OVERLAY")
    bar.thumb:SetColorTexture(colors.accent[1], colors.accent[2], colors.accent[3], 0.9)

    function bar:Set(first, shown, count)
        if count <= shown then
            self:Hide()
            return
        end

        local height = self:GetHeight()
        local thumb = math.max(12, height * shown / count)
        local y = (height - thumb) * (first - 1) / (count - shown)
        self.thumb:SetHeight(thumb)
        self.thumb:ClearAllPoints()
        self.thumb:SetPoint("TOPLEFT", 0, -y)
        self.thumb:SetPoint("TOPRIGHT", 0, -y)
        self.first, self.count = first, count
        self:Show()
    end

    bar:Hide()
    return bar
end

-- The Grimoire's page, for both of its windows: the dark page, a 2 pixel edge in its own purple,
-- and a metal corner in each corner. The edge and corners sit on a plain frame above the rows,
-- so they never take a click.
local PAGE_MEDIA = "Interface\\AddOns\\MaliShards\\media\\"
local PAGE_EDGE = { 0x5a / 255, 0x35 / 255, 0x76 / 255 }

local function PageEdges(frame)
    local size = 2 * lite.Pixel(frame)
    frame.edges.top:SetHeight(size)
    frame.edges.bottom:SetHeight(size)
    frame.edges.left:SetWidth(size)
    frame.edges.right:SetWidth(size)
end

function ns.Page(frame)
    frame.page = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    frame.page:SetAllPoints()
    frame.page:SetTexture(PAGE_MEDIA .. "grimoire\\page")

    frame.trim = CreateFrame("Frame", nil, frame)
    frame.trim:SetAllPoints()
    frame.trim:SetFrameLevel(frame:GetFrameLevel() + 6)
    frame.edges = {}

    for _, side in ipairs({ "top", "bottom", "left", "right" }) do
        frame.edges[side] = frame.trim:CreateTexture(nil, "BORDER")
        frame.edges[side]:SetColorTexture(PAGE_EDGE[1], PAGE_EDGE[2], PAGE_EDGE[3], 1)
    end

    frame.edges.top:SetPoint("TOPLEFT")
    frame.edges.top:SetPoint("TOPRIGHT")
    frame.edges.bottom:SetPoint("BOTTOMLEFT")
    frame.edges.bottom:SetPoint("BOTTOMRIGHT")
    frame.edges.left:SetPoint("TOPLEFT")
    frame.edges.left:SetPoint("BOTTOMLEFT")
    frame.edges.right:SetPoint("TOPRIGHT")
    frame.edges.right:SetPoint("BOTTOMRIGHT")
    PageEdges(frame)
    frame:HookScript("OnShow", PageEdges)

    frame.corners = {}

    for _, corner in ipairs({ { "TOPLEFT", 2, -2, 0, 1, 0, 1 }, { "TOPRIGHT", -2, -2, 1, 0, 0, 1 },
        { "BOTTOMLEFT", 2, 2, 0, 1, 1, 0 }, { "BOTTOMRIGHT", -2, 2, 1, 0, 1, 0 } }) do
        local texture = frame.trim:CreateTexture(nil, "ARTWORK")
        texture:SetSize(26, 26)
        texture:SetPoint(corner[1], corner[2], corner[3])
        texture:SetTexture(PAGE_MEDIA .. "grimoire\\corner")
        texture:SetTexCoord(corner[4], corner[5], corner[6], corner[7])
        frame.corners[#frame.corners + 1] = texture
    end
end

-- A title in Grenze Gotisch, or in our own font if the game can't load it.
function ns.PageTitle(frame, text)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetFont(PAGE_MEDIA .. "GrenzeGotisch-Medium.ttf", 18, "")

    if not title:GetFont() then
        lite.Font(title, 16)
    end

    local color = lite.colors.title
    title:SetTextColor(color[1], color[2], color[3])
    title:SetText(text)
    return title
end

-- A faint picture that stays one size, centered on the window, and is cut off inside the edge
-- when the window is short. Out of a fight only, when the window's height is set.
function ns.Watermark(frame, texture, size, height)
    local center, half = -height / 2, size / 2
    local high = math.min(center + half, -2)
    local low = math.max(center - half, 2 - height)

    if high <= low then
        texture:Hide()
        return
    end

    texture:ClearAllPoints()
    texture:SetPoint("TOP", frame, "TOP", 0, high)
    texture:SetSize(size, high - low)
    texture:SetTexCoord(0, 1, (center + half - high) / size, (center + half - low) / size)
    texture:Show()
end

-- Blizzard's new names first. The old ones only work while the game's old-name setting is on,
-- and Blizzard says they'll go away.
function ns.SpellKnown(spell)
    local known = C_SpellBook and C_SpellBook.IsSpellKnown or IsPlayerSpell or IsSpellKnown
    return known and known(spell) and true or false
end

function ns.Say(text, channel)
    local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    return send ~= nil and pcall(send, text, channel)
end

function ns.GameAlerts()
    if not RaidWarningFrame then
        return nil
    elseif RaidWarningUtil and RaidWarningUtil.AddMessage then
        return RaidWarningUtil.AddMessage
    elseif RaidNotice_AddMessage then
        return function(text, color)
            RaidNotice_AddMessage(RaidWarningFrame, text, color)
        end
    end
end

function ns.ClassColor(class)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]

    if color then
        return { color.r, color.g, color.b }
    end

    return lite.colors.text
end

-- What the game lets the addon read, in and out of combat. /mshards stone shows it.
ns.probes = {}

function ns.Probe(name, readable)
    local probe = ns.probes[name] or {}
    ns.probes[name] = probe
    local when = ns.Bool(UnitAffectingCombat("player")) ~= false and "combat" or "calm"
    probe[when] = readable and "readable" or "hidden"
end

-- Buffs lock in fights, and in PvP and timed dungeons even out of combat.
function ns.AurasLocked()
    return InCombatLockdown() or ns.Bool(ns.Ask(C_Secrets and C_Secrets.ShouldAurasBeSecret)) == true
end

-- A buff's spell ID, end time and caster. false when the game won't say, nil past the last one.
function ns.Buff(unit, index)
    if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
        local ok, aura = pcall(C_UnitAuras.GetBuffDataByIndex, unit, index)

        if not ok or ns.IsSecret(aura) then
            return false
        elseif not aura then
            return nil
        elseif ns.IsSecret(aura.spellId) then
            return false
        end

        return aura.spellId, aura.expirationTime, aura.sourceUnit
    end

    local ok, name, _, _, _, _, expires, source, _, _, spellID = pcall(UnitBuff, unit, index)

    if not ok or ns.IsSecret(name) or ns.IsSecret(spellID) then
        return false
    elseif name == nil then
        return nil
    end

    return spellID, expires, source
end

local function Plural(count, word)
    return count .. " " .. word .. (count == 1 and "" or "s")
end

function ns.Words(seconds)
    if seconds >= 60 then
        return Plural(math.ceil(seconds / 60), "minute")
    end

    return Plural(math.max(1, math.ceil(seconds)), "second")
end

-- A big line in the raid warning spot, on your screen only. Uses the game's own frame
-- when it's there, or a small one of ours in the same place.
local alertFrame

local function OwnAlert(lines)
    if not alertFrame then
        alertFrame = CreateFrame("Frame", nil, UIParent)
        alertFrame:SetSize(800, 60)
        alertFrame:SetPoint("TOP", 0, -248)
        alertFrame:SetFrameStrata("HIGH")
        alertFrame.lines = {}

        for i = 1, 2 do
            local line = alertFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
            line:SetPoint("TOP", 0, -(i - 1) * 30)
            alertFrame.lines[i] = line
        end

        alertFrame:SetScript("OnUpdate", function(self)
            local age = GetTime() - self.shownAt

            if age >= 5 then
                self:Hide()
            elseif age >= 4 then
                self:SetAlpha(5 - age)
            end
        end)
    end

    for i, line in ipairs(alertFrame.lines) do
        local entry = lines[i]
        line:SetText(entry and entry.text or "")

        if entry then
            line:SetTextColor(entry.color[1], entry.color[2], entry.color[3])
        end
    end

    alertFrame.shownAt = GetTime()
    alertFrame:SetAlpha(1)
    alertFrame:Show()
end

-- Sounds for raid alerts, when "Play a sound with raid alerts" is on: the raid warning horn
-- for "do something now", a shadowy warlock impact for bad news, a small bell for heads-ups.
ns.SOUNDS = { horn = 8959, impact = 116238, bell = 6555 }
local lastSound = 0

local function AlertSound(sound)
    if not db or not db.alertSound or not ns.SOUNDS[sound] or GetTime() - lastSound < 2 then
        return
    end

    lastSound = GetTime()
    PlaySound(ns.SOUNDS[sound], "Master")
end

-- /mshards debug sounds: each sound in use, two seconds apart, named in chat.
local SOUND_TEST = {
    { 8959, "Raid warning horn" },
    { 116238, "Warlock impact" },
    { 6555, "Small bell" },
}

local function TestSounds(index)
    index = index or 1
    local sound = SOUND_TEST[index]

    if not sound then
        return
    end

    Message("Sound " .. index .. " of " .. #SOUND_TEST .. ": " .. sound[2] .. " (" .. sound[1] .. ")")
    PlaySound(sound[1], "Master")
    C_Timer.After(2, function() TestSounds(index + 1) end)
end

function ns.RaidAlert(text, color, detail, sound)
    AlertSound(sound)
    local lines = { { text = text, color = color } }

    if detail then
        lines[2] = { text = detail, color = lite.colors.text }
    end

    local add = ns.GameAlerts()

    if add then
        for _, entry in ipairs(lines) do
            add(entry.text, { r = entry.color[1], g = entry.color[2], b = entry.color[3] })
        end
    else
        OwnAlert(lines)
    end
end

-- Every reminder is a line in chat, and with "Show raid alerts" on, the big line too.
function ns.Alert(chat, title, color, detail, sound)
    Message(chat)

    if db and db.raidAlerts then
        ns.RaidAlert(title, color, detail, sound)
    end
end

-- A short record of anything that gets in trimming's way, kept in saved variables so
-- it survives a reload or a disabled addon. Repeats of the same event share one line.
local function Log(text)
    if not db then
        return
    end

    local now = date("%Y-%m-%d %H:%M")
    local last = db.log[#db.log]

    if last and last.text == text then
        last.count = (last.count or 1) + 1
        last.latest = now
        return
    end

    table.insert(db.log, { time = now, text = text })

    while #db.log > LOG_SIZE do
        table.remove(db.log, 1)
    end
end

ns.Log = Log

local function ShowLog()
    if #db.log == 0 then
        Message("Nothing logged yet.")
        return
    end

    Message("Recent events, oldest first:")

    for _, entry in ipairs(db.log) do
        local repeats = ""

        if entry.count then
            repeats = " (x" .. entry.count .. ", last " .. entry.latest .. ")"
        end

        print("  " .. entry.time .. "  " .. entry.text .. repeats)
    end
end

-- Inventory
local function ScanShards()
    local total, target = 0, nil
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4

    for bag = 0, lastBag do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)

            if info and info.itemID == SHARD_ID then
                total = total + info.stackCount

                if not target and not info.isLocked then
                    target = { bag = bag, slot = slot }
                end
            end
        end
    end

    return total, target
end

-- Shards don't stack, so a soul bag holds one per slot. Soul bags are bag family 4.
local function SoulBagSlots()
    local total = 0
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4

    for bag = 1, lastBag do
        local _, family = C_Container.GetContainerNumFreeSlots(bag)

        if type(family) == "number" and not ns.IsSecret(family) and family % 8 >= 4 then
            total = total + C_Container.GetContainerNumSlots(bag)
        end
    end

    return total
end

local function Carried()
    if pending > 0 and GetTime() - lastTrim > 3 then
        pending = 0
    end

    return shardCount - pending
end

local function Excess()
    return db and math.max(0, Carried() - db.max) or 0
end

local function Refresh()
    if not db or not view.count then
        return
    end

    local carried, excess = Carried(), Excess()
    view.count:SetText(carried)
    view.kept:SetText("/ " .. db.max .. " kept")
    view.match:SetEnabled(SoulBagSlots() > 0)
    view.gauge:Set(carried, db.max)
    view.trim:SetEnabled(excess > 0)
end

local function UpdateCount()
    local before = shardCount
    shardCount = ScanShards()
    pending = math.max(0, pending - math.max(0, before - shardCount))
    Refresh()
end

-- Settings
-- An empty box just goes back to the current amount; only real mistakes get a message.
local function SetKeep(value)
    local amount = tonumber(value)

    if amount and amount >= 0 and amount <= 200 and amount == math.floor(amount) then
        db.max = amount
        Refresh()
    elseif value ~= "" then
        Message("Keep must be a whole number from 0 to 200.")
    end

    if keepInput then
        keepInput:SetText(tostring(db.max))
    end
end

-- Deletion. Returns true when a shard was deleted. Quiet calls (from trim as you play)
-- skip the chat messages.
local function Trim(quiet, source)
    if not db or InCombatLockdown() then
        return false
    end

    local combat = UnitAffectingCombat("player")

    if type(issecretvalue) == "function" and issecretvalue(combat) then
        return false
    end

    if combat then
        return false
    end

    if GetCursorInfo() ~= nil then
        if not quiet then
            Message("Empty your cursor first. Nothing deleted.")
        end

        return false
    end

    if Excess() <= 0 then
        return false
    end

    local _, target = ScanShards()

    if not target then
        return false
    end

    local info = C_Container.GetContainerItemInfo(target.bag, target.slot)

    if not info or info.itemID ~= SHARD_ID or info.isLocked then
        return false
    end

    if info.stackCount > 1 then
        C_Container.SplitContainerItem(target.bag, target.slot, 1)
    else
        C_Container.PickupContainerItem(target.bag, target.slot)
    end

    local kind, itemID = GetCursorInfo()

    if kind ~= "item" or itemID ~= SHARD_ID then
        ClearCursor()
        return false
    end

    local success = pcall(DeleteCursorItem)

    if not success or GetCursorInfo() ~= nil then
        ClearCursor()

        if source == "keys" then
            Log("Trim blocked by the game (key press)")
        elseif source == "clicks" then
            Log("Trim blocked by the game (world click)")
        else
            Log("Trim blocked by the game (button, macro or keybinding)")
        end

        if not quiet then
            Message("Deletion did not complete; the client may be restricting it.")
        end

        return false, "blocked"
    end

    pending = pending + 1
    lastTrim = GetTime()
    blockStreak = 0
    Refresh()
    return true
end

function MaliShards_Delete()
    Trim(false)
end

-- Bindings
local deleteButton = CreateFrame("Button", "MaliShardsDeleteButton", UIParent)
deleteButton:RegisterForClicks("LeftButtonUp")
deleteButton:SetScript("OnClick", MaliShards_Delete)

BINDING_HEADER_MALISHARDS = "MaliShards"
BINDING_NAME_MALISHARDS_DELETE = "Trim Soul Shard"

-- Trim as you play: MaliInput hands over real key presses and world clicks, one action
-- per input across every Mali addon.
local function PassiveTrim(source)
    local trimmed, reason = Trim(true, source)

    if reason ~= "blocked" then
        return trimmed
    end

    blockStreak = blockStreak + 1

    if blockStreak >= BLOCK_ALERT and (not lastAlert or GetTime() - lastAlert >= ALERT_GAP) then
        lastAlert = GetTime()
        Log("Warned in chat: blocked " .. blockStreak .. " times in a row")
        print(PREFIX .. "|cffff5a3cTrimming has been blocked " .. blockStreak
            .. " times in a row.|r Another addon may be using the same key presses and clicks."
            .. " Trim as you play stays on and keeps trying.")
    end

    return true
end

local function SetPassive(source, enabled)
    db[source] = enabled and true or false
    local applied = input.Set("MaliShards", source == "trimOnKeys" and "keys" or "clicks", db[source])

    if syncSwitches then
        syncSwitches()
    end

    if not applied then
        Message("Trim on key press will switch " .. (enabled and "on" or "off") .. " when combat ends.")
    end
end

-- Macro creation
local function EnsureMacro(quiet)
    if InCombatLockdown() then
        if not quiet then
            Message("Create the macro outside combat.")
        end

        return
    end

    local existing = GetMacroIndexByName("MaliShards")

    if existing and existing > 0 then
        local _, _, body = GetMacroInfo(existing)

        if quiet then
            return
        elseif body == MACRO_BODY then
            Message("The MaliShards macro is ready in your macro list.")
        else
            Message("A different macro named MaliShards exists. It was not changed.")
        end

        return
    end

    local success, macroID = pcall(CreateMacro, "MaliShards", MACRO_ICON, MACRO_BODY, true)

    if success and macroID then
        Message("Created the character macro MaliShards. Drag it from /macro to your bar.")
    elseif not quiet then
        Message("Could not create the macro. Check for free character macro slots.")
    end
end

-- Window helpers
local function TogglePanel()
    if not panel then
        return
    end

    if panel:IsShown() then
        panel:Hide()
    else
        panel:Show()
    end
end

-- Minimap position
local function PositionMinimapButton()
    local angle = math.rad(db.angle)
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint(
        "CENTER", Minimap, "CENTER",
        math.cos(angle) * (Minimap:GetWidth() / 2 + 8),
        math.sin(angle) * (Minimap:GetHeight() / 2 + 8)
    )
end

local function PassiveSummary()
    if db.trimOnKeys and db.trimOnClicks then
        return "keys and clicks"
    elseif db.trimOnKeys then
        return "keys"
    elseif db.trimOnClicks then
        return "clicks"
    end

    return "off"
end

-- The family's minimap tooltip look: dusty rose labels, peach values, violet clicks, lilac actions.
local function TooltipInfo(label, value)
    GameTooltip:AddLine("|cffd08fb0" .. label .. ":|r |cfff2b48c" .. value .. "|r")
end

local function TooltipClick(click, action)
    GameTooltip:AddLine("|cff8787ed" .. click .. "|r|cffd6cdf2: " .. action .. "|r")
end

ns.TooltipClick = TooltipClick

-- Interface
local function BuildUI()
    panel = CreateFrame("Frame", "MaliShardsPanel", UIParent)
    panel:SetSize(310, 274)
    panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    lite.Panel(panel)
    panel:SetPoint("CENTER", UIParent, "CENTER", db.x or 0, db.y or 0)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        local parentX, parentY = UIParent:GetCenter()
        db.x = x - parentX
        db.y = y - parentY
    end)

    local pages = {}

    for i = 1, 3 do
        pages[i] = CreateFrame("Frame", nil, panel)
        pages[i]:SetAllPoints()
        pages[i]:Hide()
    end

    ns.pages = { shards = pages[1], soulstone = pages[2], buffs = pages[3] }
    local tabs = lite.TabHeader(panel, { "Shards", "Soulstone", "Buffs" }, function(index)
        db.tab = index

        for i, frame in ipairs(pages) do
            frame:SetShown(i == index)
        end
    end, "MaliShards")
    local page = pages[1]
    view.count = lite.Text(page, 26, lite.colors.title)
    -- The window is as wide as the title row needs, never under 310, and the same on every
    -- tab. Things on the right sit a fixed distance from the right edge.
    local width = math.max(310, math.ceil(tabs.right) + 12 + 22 + 4)
    panel:SetSize(width, 274)
    local half = math.floor((width - 36) / 2)
    ns.layout = { width = width, half = half, right = width - 14 - half, stepper = width - 130 }
    view.count:SetPoint("TOPLEFT", 14, -40)
    view.kept = lite.Text(page, 13, lite.colors.muted)
    view.kept:SetPoint("BOTTOMLEFT", view.count, "BOTTOMRIGHT", 6, 2)
    view.match = lite.Button(page, "Match Soul Bag", half, ns.layout.right, -40, function()
        SetKeep(SoulBagSlots())
    end)
    view.gauge = lite.Gauge(page, width - 28)
    view.gauge:SetPoint("TOPLEFT", 14, -82)

    local label = lite.Text(page, 12, lite.colors.muted)
    label:SetPoint("TOPLEFT", 14, -110)
    label:SetText("Keep")

    keepInput = lite.Stepper(page, ns.layout.stepper, -104, function(step)
        SetKeep(math.max(0, math.min(200, db.max + step)))
    end)
    keepInput:SetMaxLetters(3)
    keepInput:SetText(tostring(db.max))
    keepInput:SetScript("OnEnterPressed", function(self)
        SetKeep(self:GetText())
        self:ClearFocus()
    end)
    keepInput:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(db.max))
        self:ClearFocus()
    end)
    keepInput:HookScript("OnEditFocusLost", function(self)
        SetKeep(self:GetText())
    end)

    view.trim = lite.Button(page, "Trim one", half, 14, -149, MaliShards_Delete, true, "scissors")
    lite.Button(page, "Create macro", half, ns.layout.right, -149, function()
        EnsureMacro(false)
    end)

    lite.Section(page, "Trim as you play", -198)
    local keys = lite.Switch(page, "On key press", -214, function(on)
        SetPassive("trimOnKeys", on)
    end, "Each key you press trims one extra shard. Never in a fight.")
    local clicks = lite.Switch(page, "On world click", -238, function(on)
        SetPassive("trimOnClicks", on)
    end, "Each click in the world trims one extra shard. Never in a fight.")

    syncSwitches = function()
        keys:SetOn(db.trimOnKeys)
        clicks:SetOn(db.trimOnClicks)
    end


    for _, module in ipairs(ns.modules) do
        if module.Options then
            module.Options(ns.pages)
        end
    end

    tabs:Select(db.tab)

    -- A click anywhere on a window brings all of it to the front, and the one opened last
    -- starts in front.
    panel:SetToplevel(true)
    panel:HookScript("OnShow", function(self)
        self:Raise()
        syncSwitches()
        Refresh()
    end)
    table.insert(UISpecialFrames, "MaliShardsPanel")
    panel:Hide()

    minimapButton = CreateFrame("Button", "MaliShardsMinimapButton", Minimap)
    minimapButton:SetSize(31, 31)
    minimapButton:SetFrameStrata("MEDIUM")
    minimapButton:SetFrameLevel(8)
    local background = minimapButton:CreateTexture(nil, "BACKGROUND")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetSize(20, 20)
    background:SetPoint("TOPLEFT", 7, -5)
    local icon = minimapButton:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(lite.ICON)
    icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", 7, -6)
    local border = minimapButton:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    minimapButton:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    minimapButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    minimapButton:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            ns.summons.Toggle(self)
        else
            TogglePanel()
        end
    end)
    minimapButton:RegisterForDrag("LeftButton")
    minimapButton:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", function()
            local centerX, centerY = Minimap:GetCenter()
            local cursorX, cursorY = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()

            if math.atan2 then
                db.angle = math.deg(math.atan2(cursorY / scale - centerY, cursorX / scale - centerX))
            elseif atan2 then
                db.angle = atan2(cursorY / scale - centerY, cursorX / scale - centerX)
            end

            PositionMinimapButton()
        end)
    end)
    minimapButton:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    minimapButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("MaliShards")
        TooltipInfo("Shards", Carried() .. "/" .. db.max)
        TooltipClick("Left-click", "settings")
        TooltipClick("Right-click", "summons")
        TooltipClick("Drag", "move")
        GameTooltip:Show()
    end)
    minimapButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    PositionMinimapButton()
    minimapButton:SetShown(not db.hideMinimap)
end

-- Commands
local function ShowHelp()
    Message("/mshards - Open or close the window")
    Message("/mshards keep N - Keep N shards (0-200)")
    Message("/mshards status - Show your shards, how many you keep, and trim as you play")
    Message("/mshards delete - Trim one excess shard")
    Message("/mshards keys - Turn trimming on key press on or off")
    Message("/mshards clicks - Turn trimming on world click on or off")
    Message("/mshards macro - Create the macro")
    Message("/mshards minimap - Show or hide the minimap icon")
    Message("/mshards summon - Open or close the Summoning Grimoire")
    Message("/mshards stone - Show what the game lets MaliShards see, for testing")
    Message("/mshards log - Show recent events, for troubleshooting")
end

SLASH_MALISHARDS1 = "/malishards"
SLASH_MALISHARDS2 = "/mshards"

SlashCmdList.MALISHARDS = function(message)
    if not db then
        return
    end

    local command, argument = message:lower():match("^%s*(%S*)%s*(.-)%s*$")

    if command == "" then
        TogglePanel()
    elseif command == "keep" or command == "set" then
        if argument == "" then
            Message("Keeping " .. db.max .. " shards. Type /mshards keep N to change it.")
        else
            SetKeep(argument)
        end
    elseif command == "delete" or command == "trim" then
        MaliShards_Delete()
    elseif command == "status" then
        Message(Carried() .. " shards, keeping " .. db.max .. ". Trim as you play: "
            .. PassiveSummary() .. ".")
    elseif command == "keys" or command == "clicks" then
        local source = command == "keys" and "trimOnKeys" or "trimOnClicks"
        SetPassive(source, not db[source])
        Message("Trim on " .. (command == "keys" and "key press" or "world click") .. " is "
            .. (db[source] and "on." or "off."))
    elseif command == "macro" then
        EnsureMacro(false)
    elseif command == "minimap" then
        db.hideMinimap = not db.hideMinimap

        if minimapButton then
            minimapButton:SetShown(not db.hideMinimap)
        end

        Message("Minimap icon " .. (db.hideMinimap and "hidden." or "shown."))
    elseif command == "summon" or command == "summons" then
        ns.summons.Toggle(minimapButton:IsShown() and minimapButton or nil)
    elseif command == "stone" then
        ns.stone.Report()
    elseif command == "debug" and argument == "summons" then
        ns.summons.Debug()
    elseif command == "debug" and (argument == "stoned" or argument == "stoned raid") then
        ns.stone.Debug(argument == "stoned raid")
    elseif command == "debug" and argument == "sounds" then
        TestSounds()
    elseif command == "log" then
        if argument == "clear" then
            db.log = {}
            Message("Log cleared.")
        else
            ShowLog()
        end
    else
        ShowHelp()
    end
end

-- Events
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", function(self, event, name, detail)
    if event == "ADDON_LOADED" and name == addonName then
        if type(MaliShardsDB) ~= "table" then
            MaliShardsDB = {}
        end

        db = MaliShardsDB
        local amount = tonumber(db.max)

        if not amount or amount < 0 or amount > 200 or amount ~= math.floor(amount) then
            amount = 16
        end

        db.max = amount

        if type(db.log) ~= "table" then
            db.log = {}
        end

        if type(db.angle) ~= "number" then
            db.angle = 220
        end

        db.trimOnKeys = db.trimOnKeys ~= false
        db.trimOnClicks = db.trimOnClicks ~= false

        db.alertSound = db.alertSound == true
        db.raidAlerts = db.raidAlerts ~= false

        if db.tab ~= 2 and db.tab ~= 3 then
            db.tab = 1
        end

        for _, module in ipairs(ns.modules) do
            if module.Load then
                module.Load(db)
            end
        end

        input.Register("MaliShards", {
            keys = db.trimOnKeys,
            clicks = db.trimOnClicks,
            ready = function()
                return Excess() > 0
            end,
            act = PassiveTrim,
        })
    elseif event == "PLAYER_LOGIN" and db then
        BuildUI()
        UpdateCount()

        for _, module in ipairs(ns.modules) do
            if module.Login then
                module.Login()
            end
        end

        local getMetadata = C_AddOns and C_AddOns.GetAddOnMetadata
        Log("Loaded " .. (getMetadata and getMetadata(addonName, "Version") or addonName))
        Message("Loaded. /mshards help to list commands.")

        if not db.macroOffered then
            db.macroOffered = true
            EnsureMacro(true)
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        UpdateCount()
    elseif (event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN")
        and type(name) == "string" and name:find("^Mali") then
        Log("Game " .. (event == "ADDON_ACTION_FORBIDDEN" and "forbade " or "blocked ") .. name
            .. " from " .. tostring(detail))
    end
end)
