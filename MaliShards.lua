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

-- Shards deleted since the bags last updated. WoW reports bag changes a moment after a
-- delete, so without this, fast inputs would see the old count and trim past the keep amount.
local pending = 0
local shardCount = 0

-- Passive trims blocked in a row. Another addon can spend an input first, so a block
-- never switches trimming off; a long streak only earns a warning.
local blockStreak, lastAlert = 0, nil

-- Messages
local function Message(text)
    print("|cffae77ffMaliShards:|r " .. text)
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

local function Excess()
    return db and math.max(0, shardCount - pending - db.max) or 0
end

local function Refresh()
    if not db or not view.count then
        return
    end

    local carried, excess = shardCount - pending, Excess()
    view.count:SetText(carried)
    view.kept:SetText("/ " .. db.max .. " kept")
    view.badge:Set(excess > 0 and (excess .. " to trim") or "all good", excess > 0)
    view.gauge:Set(carried, db.max)
    view.trim:SetEnabled(excess > 0)
end

local function UpdateCount()
    shardCount = ScanShards()
    pending = 0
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
        print("|cffae77ffMaliShards:|r |cffff5a3cTrimming has been blocked " .. blockStreak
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

-- Interface
local function BuildUI()
    panel = CreateFrame("Frame", "MaliShardsPanel", UIParent)
    panel:SetSize(270, 262)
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

    lite.Header(panel, "MaliShards")

    view.count = lite.Text(panel, 26, lite.colors.title)
    view.count:SetPoint("TOPLEFT", 14, -52)
    view.kept = lite.Text(panel, 13, lite.colors.muted)
    view.kept:SetPoint("BOTTOMLEFT", view.count, "BOTTOMRIGHT", 6, 2)
    view.badge = lite.Badge(panel)
    view.badge:SetPoint("TOPRIGHT", -14, -58)
    view.gauge = lite.Gauge(panel, 242)
    view.gauge:SetPoint("TOPLEFT", 14, -90)

    local label = lite.Text(panel, 12, lite.colors.muted)
    label:SetPoint("TOPLEFT", 14, -114)
    label:SetText("Keep")

    local fewer = lite.IconButton(panel, "chevron-left", 26, 12)
    fewer:SetPoint("TOPLEFT", 140, -108)
    fewer:SetScript("OnClick", function()
        SetKeep(math.max(0, db.max - 1))
    end)
    keepInput = lite.EditBox(panel, 52, 172, -108)
    keepInput:SetNumeric(true)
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
    local more = lite.IconButton(panel, "chevron-right", 26, 12)
    more:SetPoint("TOPLEFT", 230, -108)
    more:SetScript("OnClick", function()
        SetKeep(math.min(200, db.max + 1))
    end)

    view.trim = lite.Button(panel, "Trim one", 117, 14, -146, MaliShards_Delete, true, "scissors")
    lite.Button(panel, "Create macro", 117, 139, -146, function()
        EnsureMacro(false)
    end)

    lite.Section(panel, "Trim as you play", -186)
    local keys = lite.Switch(panel, "On key press", -202, function(on)
        SetPassive("trimOnKeys", on)
    end, "Each key you press out of combat trims one excess shard. Your keys work exactly as usual.")
    local clicks = lite.Switch(panel, "On world click", -226, function(on)
        SetPassive("trimOnClicks", on)
    end, "Each click in the game world out of combat trims one excess shard.")

    syncSwitches = function()
        keys:SetOn(db.trimOnKeys)
        clicks:SetOn(db.trimOnClicks)
    end

    panel:HookScript("OnShow", function()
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
            MaliShards_Delete()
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
        GameTooltip:AddLine("Shards: " .. (shardCount - pending) .. " / Keep: " .. db.max, 1, 1, 1)
        GameTooltip:AddLine("Trim as you play: " .. PassiveSummary(), 1, 1, 1)
        GameTooltip:AddLine("Left-click: settings", 0.7, 0.7, 0.7)
        GameTooltip:AddLine("Right-click: trim one excess shard", 0.7, 0.7, 0.7)
        GameTooltip:AddLine("Drag: move", 0.7, 0.7, 0.7)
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
        Message((shardCount - pending) .. " shards, keeping " .. db.max .. ". Trim as you play: "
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
