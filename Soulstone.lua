-- The Soulstone icon: who has your stone, how long is left, and a click to make or give one.
local _, ns = ...
local lite = ns.lite
local stone = {}
ns.stone = stone
table.insert(ns.modules, stone)

local MEDIA = "Interface\\AddOns\\MaliShards\\media\\"
local TIMER_FONT = MEDIA .. "Inter-Bold.ttf"
local DURATION = 1800
local LOW = 120
local GLOW_TIME = 60
local MISSING_TIME = 2
local SETTLE_TIME = 5
local ADOPT_EVERY = 5
local DEFAULT_X, DEFAULT_Y = 0, -180

-- Item, the spell that makes it, and the buff it gives, lowest rank first.
local STONES = {
    { item = 5232, create = 693, buff = 20707 },
    { item = 16892, create = 20752, buff = 20762 },
    { item = 16893, create = 20755, buff = 20763 },
    { item = 16895, create = 20756, buff = 20764 },
    { item = 16896, create = 20757, buff = 20765 },
}
local BUFFS, ITEMS = {}, {}

for rank, entry in ipairs(STONES) do
    entry.rank = rank
    BUFFS[entry.buff] = entry
    ITEMS[entry.item] = entry
end

-- Who goes first in "Who gets stoned?", a class at a time: those who can bring others back
-- (priests, paladins, druids), then shamans, who can often get up on their own, then everybody
-- else, then you. The lines in a short list sit between those three, not every class.
local ORDER = { PRIEST = 1, PALADIN = 2, DRUID = 3, SHAMAN = 4 }
local REACH = 5697
local OTHERS, YOU = 5, 6
local LIST_ROWS = 8
local LIST_WIDTH, LIST_TOP, LIST_BOTTOM = 240, -48, 11
local STONE_ART = 176
local HOVER = { 0x7a / 255, 0x3f / 255, 0xb8 / 255, 0.24 }

-- /mshards debug stoned: made-up players for a screenshot, and a made-up raid for trying the
-- wheel. Clicking a name only closes it.
local FAKE_PARTY = {
    { name = "Aldric Vane", class = "PRIEST" },
    { name = "Thistle Moonbrook", class = "DRUID" },
    { name = "Tovan Rainmantle", class = "SHAMAN" },
    { name = "Brakka Ironfist", class = "WARRIOR" },
}

local FAKE_RAID = {
    { name = "Brakka Ironfist", class = "WARRIOR" },
    { name = "Aldric Vane", class = "PRIEST" },
    { name = "Tovan Rainmantle", class = "SHAMAN" },
    { name = "Gareth Dawnmere", class = "PALADIN" },
    { name = "Thistle Moonbrook", class = "DRUID" },
    { name = "Seren Hollowell", class = "PRIEST", dead = true },
    { name = "Maximilianus Stormwhisper", class = "MAGE" },
    { name = "Yara Tidecaller", class = "SHAMAN" },
    { name = "Ilsa Brightwater", class = "PALADIN" },
    { name = "Fennick Oakhollow", class = "DRUID" },
    { name = "Marit Ashgrove", class = "PRIEST" },
    { name = "Corwin Ashby", class = "PALADIN" },
    { name = "Wren Mossdale", class = "DRUID" },
}

local CLASS_NAMES = { PRIEST = "Priest", PALADIN = "Paladin", DRUID = "Druid", SHAMAN = "Shaman", WARRIOR = "Warrior",
    MAGE = "Mage" }

local function hex(value)
    return { tonumber(value:sub(2, 3), 16) / 255, tonumber(value:sub(4, 5), 16) / 255,
        tonumber(value:sub(6, 7), 16) / 255 }
end

local MAGENTA, VIOLET, GREEN, SPARK = hex("#ff3fae"), hex("#b06cff"), hex("#6cff9a"), hex("#ffd6ec")
local LOOKS = {
    empty = { texture = "empty", ring = MAGENTA, light = hex("#ffb0dc"), alarm = true },
    ready = { texture = "magenta", ring = MAGENTA, light = hex("#ffb0dc"), pulse = true },
    you = { texture = "violet", ring = VIOLET, light = hex("#d6b0ff") },
    party = { texture = "green", ring = GREEN, light = hex("#b4ffcd") },
    cooldown = { texture = "magenta", ring = MAGENTA, light = hex("#ffb0dc"), dim = true },
}

local db, icon, list, ticker
local holder, found, pendingUnit, pendingTarget, lastApplied
local glowUntil = 0
local cooling, ranOutAt = false, nil
local settleUntil, nextAdopt, lastState = 0, 0, nil
local armPending, placePending = false, false
local tipToken = 0
local controls = {}

-- Reading the game
local function Readable(value)
    return value ~= nil and not ns.IsSecret(value)
end

local function IsWarlock()
    local _, class = UnitClass("player")
    return Readable(class) and class == "WARLOCK"
end

local function InGroup()
    return ns.Bool(IsInGroup()) == true
end

local function Known()
    for rank = #STONES, 1, -1 do
        if ns.SpellKnown(STONES[rank].create) then
            return STONES[rank]
        end
    end
end

local function ItemName(entry)
    local name

    if C_Item and C_Item.GetItemNameByID then
        name = C_Item.GetItemNameByID(entry.item)
    elseif GetItemInfo then
        name = GetItemInfo(entry.item)
    end

    return Readable(name) and name or "Soulstone"
end

local function ScanBags()
    local best
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4

    for bag = 0, lastBag do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local entry = info and ITEMS[info.itemID]

            if entry and (not best or entry.rank > best.entry.rank) then
                best = { entry = entry, bag = bag, slot = slot }
            end
        end
    end

    found = best
end

-- The game can briefly have no answer for an item's cooldown. Rather than read that as
-- ready, use the end time from the last real answer.
local cooldownEnds
local missedAnswers = 0

local function CooldownLeft(entry)
    local get = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    entry = entry or (found and found.entry) or Known()

    if not get or not entry then
        return 0
    end

    local start, duration = ns.Ask(get, entry.item)

    if not Readable(start) or not Readable(duration) then
        missedAnswers = missedAnswers + 1
        return cooldownEnds and math.max(0, cooldownEnds - GetTime()) or 0
    end

    if duration <= 1.5 then
        return 0
    end

    cooldownEnds = start + duration
    return math.max(0, cooldownEnds - GetTime())
end

local function GroupUnits()
    local units = { "player" }

    for i = 1, 4 do
        if ns.Bool(UnitExists("party" .. i)) then
            units[#units + 1] = "party" .. i
        end
    end

    return units
end

local function UnitFor(target)
    if not target then
        return nil
    end

    local units = GroupUnits()

    if ns.Bool(IsInRaid()) then
        for i = 1, 40 do
            units[#units + 1] = "raid" .. i
        end
    end

    for _, unit in ipairs(units) do
        local guid = UnitGUID(unit)

        if target.guid and Readable(guid) and guid == target.guid then
            return unit
        end
    end

    for _, unit in ipairs(units) do
        if ns.SameName(ns.FullName(unit), target.name) then
            return unit
        end
    end

    for _, unit in ipairs(units) do
        local first = UnitName(unit)

        if Readable(first) and ns.SameName(first, target.name) then
            return unit
        end
    end
end

-- The group member you have targeted, if any.
local function TargetInGroup()
    if ns.Bool(UnitExists("target")) ~= true then
        return nil
    end

    for _, unit in ipairs(GroupUnits()) do
        if ns.Bool(UnitIsUnit("target", unit)) then
            return unit
        end
    end
end

local AurasLocked, GetBuff, Words = ns.AurasLocked, ns.Buff, ns.Words

-- "yes" with the end time and whether the game confirms it's yours, "no", or "unknown"
-- when the game hides it or they're out of sight.
local function ScanBuff(unit)
    if AurasLocked() then
        ns.Probe("buffs", false)
        return "unknown"
    end

    if ns.Bool(ns.Ask(UnitIsVisible, unit)) ~= true then
        return "unknown"
    end

    for index = 1, 40 do
        local spellID, expires, source = GetBuff(unit, index)

        if spellID == nil then
            ns.Probe("buffs", true)
            return "no"
        elseif spellID == false then
            ns.Probe("buffs", false)
            return "unknown"
        end

        local confirmed = Readable(source) and source == "player"

        if BUFFS[spellID] and (confirmed or not Readable(source)) then
            ns.Probe("buffs", true)
            return "yes", Readable(expires) and expires > 0 and expires or nil, confirmed
        end
    end

    return "no"
end

-- Time
local function Short(seconds)
    if seconds > 60 then
        return tostring(math.ceil(seconds / 60))
    elseif seconds > 0 then
        return math.ceil(seconds) .. "s"
    end
end

-- Saved tracking uses real time, so a stone survives a reload or a relog.
local function SaveHolder()
    if not db then
        return
    end

    if not holder then
        db.stoneHolder = nil
        return
    end

    db.stoneHolder = {
        name = holder.name,
        guid = holder.guid,
        class = holder.class,
        self = holder.self,
        confirmed = holder.confirmed,
        endsAt = time() + (holder.expires - GetTime()),
        startedAt = time() - (GetTime() - holder.started),
    }
end

local function LoadHolder()
    local saved = db.stoneHolder

    if type(saved) ~= "table" or type(saved.endsAt) ~= "number" or saved.endsAt <= time() then
        db.stoneHolder = nil
        return
    end

    holder = {
        name = saved.name,
        guid = saved.guid,
        class = saved.class,
        self = saved.self,
        confirmed = saved.confirmed,
        expires = GetTime() + (saved.endsAt - time()),
        started = GetTime() - (time() - (saved.startedAt or saved.endsAt - DURATION)),
        warnedLow = saved.endsAt - time() <= LOW,
    }
end

-- The icon
local function State()
    if holder then
        return holder.self and "you" or "party"
    elseif found then
        return CooldownLeft(found.entry) > 0 and "cooldown" or "ready"
    end

    return "empty"
end

local function Current()
    local state = State()
    local timer

    if state == "you" or state == "party" then
        timer = Short(holder.expires - GetTime())
    elseif state == "cooldown" then
        timer = Short(CooldownLeft(found.entry))
    end

    return state, timer, db.stoneRemind and glowUntil > GetTime()
end

-- The timer grows with the icon, a little smaller for "45s" than for minutes. Timer size
-- scales that; at its 180% top even "45s" stays inside the ring.
local function SizeTimer(text)
    local length = text and #text or 0
    local size = db.stoneSize * (length <= 2 and 40 or 34) / 140 * db.stoneTimer / 100
    size = math.floor(size * 2 + 0.5) / 2

    if icon.timerSize ~= size then
        icon.timerSize = size
        local file, _, flags = icon.timer:GetFont()
        icon.timer:SetFont(TIMER_FONT, size, "OUTLINE")

        if not icon.timer:GetFont() then
            icon.timer:SetFont(file, size, flags or "OUTLINE")
        end
    end
end

local function Paint(look)
    local style = LOOKS[look]
    icon.disk:SetTexture(MEDIA .. "stone\\" .. style.texture)
    icon.disk:SetAlpha(style.dim and 0.42 or 1)
    icon.halo:SetVertexColor(style.ring[1], style.ring[2], style.ring[3])
    icon.line:SetVertexColor(style.light[1], style.light[2], style.light[3])
    icon.glow:SetVertexColor(style.ring[1], style.ring[2], style.ring[3])
    icon.halo:SetShown(not style.dim)
    icon.line:SetAlpha(style.dim and 0.42 or 1)
    icon.halo:SetAlpha(1)

    for _, group in ipairs({ icon.haloPulse, icon.linePulse, icon.haloAlarm, icon.lineAlarm }) do
        group:Stop()
    end

    if style.alarm then
        icon.haloAlarm:Play()
        icon.lineAlarm:Play()
    elseif style.pulse then
        icon.haloPulse:Play()
        icon.linePulse:Play()
    end

    icon.cracks:Hide()
    icon.spark:SetShown(style.alarm == true)
end

local function Render()
    if not icon then
        return
    end

    local look, timer, glow = Current()

    if icon.look ~= look then
        icon.look = look
        Paint(look)
    end

    SizeTimer(timer)
    icon.timer:SetText(timer or "")

    if glow and not icon.glow:IsShown() then
        icon.glow:Show()
        icon.glowPulse:Play()
    elseif not glow and icon.glow:IsShown() then
        icon.glowPulse:Stop()
        icon.glow:Hide()
    end
end

-- The click is secure, so it can't look in your bags in a fight. Out of one, Arm() keeps the
-- icon's step in line with what's really there. In a fight the step moves on from what was
-- clicked: a fight that starts with a stone in your bags stays on using it ("sticky"), and one
-- that starts without goes make, then use, then back to make.
local ICON_PRE = [[
    if IsShiftKeyDown() then
        return false
    end

    local list = self:GetFrameRef("list")

    if list:GetAttribute("fake") and list:IsShown() then
        list:Hide()
        self:SetAttribute("type", nil)
        return false
    end

    local step = self:GetAttribute("step")

    if step == "make" then
        self:SetAttribute("type", "spell")
        return nil, "made"
    elseif step ~= "give" or (self:GetAttribute("cooling") and not PlayerInCombat()) then
        self:SetAttribute("type", nil)
        return false
    elseif PlayerInGroup() then
        self:SetAttribute("type", nil)

        if list:IsShown() then
            list:Hide()
            return nil, "closed"
        end

        list:Show()
        list:Raise()
        return nil, "opened"
    end

    self:SetAttribute("type", "item")
    return nil, "used"
]]

local ICON_POST = [[
    if message == "made" then
        self:SetAttribute("step", "give")
    elseif (message == "used" or message == "closed") and not self:GetAttribute("sticky") then
        self:SetAttribute("step", "make")
    end
]]

-- A dead or released name can't take a stone, so its click does nothing and the list stays.
local ROW_PRE = [[
    local list = self:GetFrameRef("list")

    if list:GetAttribute("fake") then
        list:Hide()
        return false
    end

    local unit = self:GetAttribute("unit")

    if not unit or UnitIsDead(unit) or UnitIsGhost(unit) then
        return false
    end

    return nil, "picked"
]]

local ROW_POST = [[
    self:GetFrameRef("list"):Hide()
    local icon = self:GetFrameRef("icon")

    if not icon:GetAttribute("sticky") then
        icon:SetAttribute("step", "make")
    end
]]

-- The rows never move. Each notch of the wheel points them at the next names in the list, so it
-- scrolls in a fight too.
local LIST_WHEEL = [[
    local rows = self:GetAttribute("rows") or 8
    local count = self:GetAttribute("count") or 0
    local first = (self:GetAttribute("first") or 1) - delta

    if first > count - rows + 1 then
        first = count - rows + 1
    end

    if first < 1 then
        first = 1
    end

    self:SetAttribute("first", first)

    for i = 1, rows do
        self:GetFrameRef("row" .. i):SetAttribute("unit", self:GetAttribute("unit" .. (first + i - 1)))
    end
]]

local function Step()
    if found then
        return "give"
    elseif Known() then
        return "make"
    end

    return "none"
end

local function Cooling()
    return found ~= nil and CooldownLeft(found.entry) > 0
end

local function Answer(value)
    if value == nil or ns.IsSecret(value) then
        return nil
    end

    return value and true or false
end

-- Too far for a stone: not visible (another zone, or well off), or out of its 30 yards, which
-- Unending Breath shares and can check in a fight. With no answer from either while they're
-- visible, the click goes through. Out of a fight the stone itself can be asked too.
local function TooFar(unit)
    if unit == "player" then
        return false
    elseif Answer(ns.Ask(UnitIsVisible, unit)) == false then
        return true
    end

    local inRange = C_Spell and C_Spell.IsSpellInRange and Answer(ns.Ask(C_Spell.IsSpellInRange, REACH, unit))

    if inRange == nil and not InCombatLockdown() and C_Item and C_Item.IsItemInRange then
        local known = Known()
        local item = (found and found.entry.item) or (known and known.item)
        inRange = item and Answer(ns.Ask(C_Item.IsItemInRange, item, unit))
    end

    return inRange == false
end

-- Who the list holds: everybody in a party, or in a raid the ones who can bring people back,
-- then you.
local function Members()
    local raid = list.fake == "raid" or (not list.fake and ns.Bool(IsInRaid()) == true)
    local roster = {}

    if list.fake then
        for i, person in ipairs(list.fake == "raid" and FAKE_RAID or FAKE_PARTY) do
            roster[#roster + 1] = { unit = "fake" .. i, class = person.class, name = person.name, dead = person.dead }
        end

        roster[#roster + 1] = { unit = "player" }
    elseif raid then
        for i = 1, 40 do
            local unit = "raid" .. i

            if ns.Bool(UnitExists(unit)) then
                roster[#roster + 1] = { unit = unit }
            end
        end

        roster[#roster + 1] = { unit = "player" }
    else
        for _, unit in ipairs(GroupUnits()) do
            roster[#roster + 1] = { unit = unit }
        end
    end

    local members = {}

    for index, member in ipairs(roster) do
        if not member.class then
            local _, class = UnitClass(member.unit)
            member.class = Readable(class) and class or nil
        end

        member.group = member.unit == "player" and YOU or ORDER[member.class] or OTHERS
        member.tier = member.group <= 3 and 1 or member.group - 2
        member.index = index

        if not raid or member.group ~= OTHERS then
            members[#members + 1] = member
        end
    end

    table.sort(members, function(a, b)
        if a.group ~= b.group then
            return a.group < b.group
        end

        return a.index < b.index
    end)

    return members
end

-- "Who gets stoned?" is a secure window, so the icon's own click opens and closes it, in a
-- fight too. Out of a fight the list notes everyone on it. In one, only the text and colors
-- change, painted from whoever each row stands for right now.
local function PaintList()
    if not list then
        return
    end

    local left = found and CooldownLeft(found.entry) or 0

    if list.fake then
        list.title:SetText("Who Gets Stoned?")
    elseif not found then
        list.title:SetText("No Soulstone yet")
    elseif left > 0 then
        list.title:SetText("Ready in " .. Words(left))
    else
        list.title:SetText("Who Gets Stoned?")
    end

    local muted = lite.colors.muted

    for _, row in ipairs(list.rows) do
        local member = row:IsShown() and list.byUnit and list.byUnit[row:GetAttribute("unit")]
        local blocked

        if member then
            local unit = member.unit
            local dead, offline, far = member.dead == true, false, false

            if not member.name then
                dead = ns.Bool(ns.Ask(UnitIsDeadOrGhost, unit)) == true
                offline = ns.Bool(ns.Ask(UnitIsConnected, unit)) == false
                far = not dead and not offline and TooFar(unit)
            end

            if offline or far then
                blocked = offline and " is offline." or " is out of range."
                row.block.text = (ns.FullName(unit) or "They") .. blocked
            end

            if unit == "player" then
                row.label:SetText(ns.FullName("player") or "You")
            else
                row.label:SetText(member.name or ns.FullName(unit) or "")
            end

            if dead or offline or far then
                row.label:SetTextColor(muted[1], muted[2], muted[3])
                row.tag:SetText(dead and "Dead" or offline and "Offline" or "Too far")
            elseif unit == "player" then
                local color = lite.colors.title
                row.label:SetTextColor(color[1], color[2], color[3])
                row.tag:SetText("You")
            else
                local color = ns.ClassColor(member.class)
                local className = member.name and CLASS_NAMES[member.class] or UnitClass(unit)
                row.label:SetTextColor(color[1], color[2], color[3])
                row.tag:SetText(Readable(className) and className or "")
            end
        end

        row.block:SetShown(blocked ~= nil)
    end

    list.bar:Set(list:GetAttribute("first") or 1, LIST_ROWS, list:GetAttribute("count") or 0)
end

-- Out of a fight only: who's on the list, and which stone each name uses. By item, not bag slot,
-- so a stone made in the fight works too. A list longer than 8 scrolls, without the lines
-- between groups, since names slide past where they'd sit.
local function LayoutList()
    if not list or InCombatLockdown() then
        return
    end

    local members = Members()
    local count = #members
    local scrolls = count > LIST_ROWS
    local first = 1

    if scrolls then
        first = math.min(math.max(1, list:GetAttribute("first") or 1), count - LIST_ROWS + 1)
    end

    list.byUnit = {}

    for i = 1, math.max(count, list.count or 0) do
        local member = members[i]
        list:SetAttribute("unit" .. i, member and member.unit or nil)

        if member then
            list.byUnit[member.unit] = member
        end
    end

    list.count = count
    list:SetAttribute("count", count)
    list:SetAttribute("first", first)
    list:SetAttribute("fake", list.fake and true or nil)

    local known = Known()
    local item = not list.fake and ((found and found.entry.item) or (known and known.item))
    local y, gaps, last = LIST_TOP, 0, nil

    for _, gap in ipairs(list.gaps) do
        gap:Hide()
    end

    for i, row in ipairs(list.rows) do
        local member = members[first + i - 1]

        if member then
            if not scrolls and last and last ~= member.tier and member.group ~= YOU and gaps < #list.gaps then
                gaps = gaps + 1
                local gap = list.gaps[gaps]
                gap:ClearAllPoints()
                gap:SetPoint("TOPLEFT", 12, y - 4)
                gap:SetPoint("TOPRIGHT", -12, y - 4)
                gap:Show()
                y = y - 9
            end

            last = member.tier
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 5, y)
            row:SetPoint("TOPRIGHT", scrolls and -12 or -5, y)
            row:SetAttribute("item", item and ("item:" .. item) or nil)
            row:SetAttribute("unit", member.unit)
            ns.SecureClicks(row)
            row:Show()
            y = y - 26
        else
            row:SetAttribute("unit", nil)
            row:Hide()
        end
    end

    list:SetHeight(-y + LIST_BOTTOM)
    ns.Watermark(list, list.stone, STONE_ART, -y + LIST_BOTTOM)
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 8)
    PaintList()
end

local function BuildList()
    list = CreateFrame("Frame", "MaliShardsStoneList", UIParent, "SecureHandlerMouseWheelTemplate")
    list:SetSize(LIST_WIDTH, 100)
    list:SetFrameStrata("DIALOG")
    list:SetClampedToScreen(true)
    list:SetToplevel(true)
    -- The Grimoire's page, with a faint Soulstone in its ring behind the names and a magenta
    -- divider. Plain textures, placed only out of a fight.
    ns.Page(list)
    list.stone = list:CreateTexture(nil, "BACKGROUND", nil, -7)
    list.stone:SetTexture(MEDIA .. "stoned\\soulstone")
    list.stone:SetAlpha(0.15)
    list.divider = list:CreateTexture(nil, "ARTWORK")
    list.divider:SetSize(212, 10)
    list.divider:SetPoint("TOP", 0, -32)
    list.divider:SetTexture(MEDIA .. "stoned\\divider")
    list.divider:SetTexCoord(0, 424 / 512, 0, 20 / 32)
    list.title = ns.PageTitle(list, "Who Gets Stoned?")
    list.title:SetPoint("CENTER", list, "TOP", 0, -19)
    list.rows, list.gaps = {}, {}
    list:SetAttribute("rows", LIST_ROWS)
    list:SetAttribute("_onmousewheel", LIST_WHEEL)

    for i = 1, LIST_ROWS do
        local row = lite.ListRow(list, "SecureActionButtonTemplate", true)
        row.fill:SetColorTexture(HOVER[1], HOVER[2], HOVER[3], HOVER[4])
        row.tag:ClearAllPoints()
        row.tag:SetPoint("RIGHT", -8, 0)
        row.label:ClearAllPoints()
        row.label:SetPoint("LEFT", 8, 0)
        row.label:SetPoint("RIGHT", row.tag, "LEFT", -8, 0)
        row:SetAttribute("type", "item")
        row:SetScript("PreClick", function(self)
            if not list.fake then
                pendingUnit = { unit = self:GetAttribute("unit"), at = GetTime() }
            end
        end)
        SecureHandlerSetFrameRef(row, "list", list)
        SecureHandlerSetFrameRef(row, "icon", icon)
        SecureHandlerWrapScript(row, "OnClick", list, ROW_PRE, ROW_POST)
        SecureHandlerSetFrameRef(list, "row" .. i, row)
        -- A plain button over the name, shown when they're too far or offline: it takes the
        -- click so the stone can't fall back on you, in a fight too, and lets the wheel through.
        row.block = CreateFrame("Button", nil, row)
        row.block:SetAllPoints(row)
        row.block:SetScript("OnClick", function(self)
            ns.Message(self.text or "They're out of range.")
        end)
        row.block:Hide()
        list.rows[i] = row
    end

    list.bar = ns.ScrollBar(list, LIST_TOP - 2, 30)

    for i = 1, 2 do
        local gap = list:CreateTexture(nil, "ARTWORK")
        gap:SetHeight(1)
        gap:SetColorTexture(lite.colors.border[1], lite.colors.border[2], lite.colors.border[3], 0.6)
        list.gaps[i] = gap
    end

    list:HookScript("OnShow", PaintList)
    list:HookScript("OnMouseWheel", PaintList)
    list:HookScript("OnHide", function()
        if list.fake then
            list.fake = nil
            LayoutList()
        end
    end)
    list:Hide()
    SecureHandlerSetFrameRef(icon, "list", list)
    SecureHandlerWrapScript(icon, "OnClick", list, ICON_PRE, ICON_POST)
end

local function Arm()
    if not icon then
        return
    end

    if InCombatLockdown() then
        armPending = true
        return
    end

    armPending = false
    ns.SecureClicks(icon)
    local known, step = Known(), Step()
    local item = (found and found.entry.item) or (known and known.item)
    icon:SetAttribute("type", nil)
    icon:SetAttribute("spell", known and known.create or nil)
    icon:SetAttribute("item", item and ("item:" .. item) or nil)
    icon:SetAttribute("unit", "player")
    icon:SetAttribute("step", step)
    icon:SetAttribute("sticky", step == "give")
    icon:SetAttribute("cooling", Cooling())
    LayoutList()

    if list and list:IsShown() and not list.fake and (step ~= "give" or not InGroup()) then
        list:Hide()
    end
end

local function Place()
    if not icon then
        return
    end

    if InCombatLockdown() then
        placePending = true
        return
    end

    placePending = false
    local size = db.stoneSize
    icon:SetSize(size, size)
    icon.glow:SetSize(size * 180 / 140, size * 180 / 140)
    icon:ClearAllPoints()
    icon:SetPoint("CENTER", UIParent, "CENTER", db.stoneX, db.stoneY)

    -- The game draws the centered timer about 1.5 screen pixels left of the middle and 0.75
    -- high, whatever the text size, so both corners move back by that much
    -- in real pixels, the same at any interface scale.
    local pixel = lite.Pixel(icon)
    icon.timer:ClearAllPoints()
    icon.timer:SetPoint("TOPLEFT", 1.5 * pixel, -0.75 * pixel)
    icon.timer:SetPoint("BOTTOMRIGHT", 1.5 * pixel, -0.75 * pixel)
    icon.square:SetShown(db.stoneSquare)
    icon:SetShown(db.stoneShow and IsWarlock())
    icon.timerSize = nil
    Render()
end

local function Refresh()
    ScanBags()
    Arm()
    Render()
end

-- Alerts
local function Remind()
    return db.stoneRemind
end

local Notify = ns.Alert

local function Glow(seconds)
    glowUntil = GetTime() + seconds
end

local function SetHolder(unit, name)
    local _, class = UnitClass(unit or "")
    holder = {
        name = name or (unit and ns.FullName(unit)) or "someone",
        guid = unit and Readable(UnitGUID(unit)) and UnitGUID(unit) or nil,
        class = Readable(class) and class or nil,
        self = unit == "player",
        expires = GetTime() + DURATION,
        started = GetTime(),
    }
    glowUntil = 0
    SaveHolder()
    Refresh()
end

local function EndHolder()
    holder = nil
    SaveHolder()
    Refresh()
end

local function RanOut()
    local name, self = holder.name, holder.self
    ranOutAt = GetTime()
    EndHolder()

    if not Remind() then
        return
    end

    Glow(GLOW_TIME)

    if self then
        Notify("Your Soulstone ran out.", "Your Soulstone ran out", MAGENTA, nil, "horn")
    else
        Notify(name .. "'s Soulstone ran out.", name .. "'s Soulstone ran out", MAGENTA, nil, "horn")
    end

    Render()
end

-- The stone went early: used, clicked off, or a death the game didn't show. There's nothing
-- to do about it, and the icon shows when the next one is ready.
local function Gone()
    glowUntil = 0
    EndHolder()
end

-- The buff falls off at death, so their stone is spent the moment they die.
local function Died()
    local name = holder.name
    local ready = math.max(holder.started + DURATION - GetTime(), CooldownLeft())
    glowUntil = 0
    EndHolder()

    if not Remind() then
        return
    end

    local after = ready >= 1 and ("Your next one is ready in " .. Words(ready)) or "Your next one is ready"
    Notify(name .. " died with your Soulstone up. " .. after .. ".", name .. " died with your Soulstone up",
        lite.colors.title, after, "impact")
end

local function Check()
    if not holder then
        return
    end

    -- Your own stone showing up on you, soon after a cast for someone else, says where it went.
    if not holder.self and not holder.confirmed and GetTime() - holder.started < 60 then
        local seen, expires, confirmed = ScanBuff("player")

        if seen == "yes" and confirmed then
            local was, started, rank = holder.name, holder.started, holder.rank
            SetHolder("player")
            holder.started, holder.rank, holder.confirmed = started, rank, true
            holder.expires = expires and expires <= started + DURATION + 5 and expires or started + DURATION
            SaveHolder()

            if ns.Log then
                ns.Log("Soulstone: it showed up on you, not " .. was)
            end

            return
        end
    end

    local left = holder.expires - GetTime()
    local unit = UnitFor(holder)
    local seen, expires

    if unit then
        if not holder.guid and Readable(UnitGUID(unit)) then
            holder.guid = UnitGUID(unit)
        end

        if not holder.class then
            local _, class = UnitClass(unit)
            holder.class = Readable(class) and class or nil
        end

        local dead = ns.Bool(ns.Ask(UnitIsDeadOrGhost, unit))
        ns.Probe("deaths", dead ~= nil)

        if dead == true and not holder.self and ns.Bool(ns.Ask(UnitIsFeignDeath, unit)) ~= true then
            Died()
            return
        end

        seen, expires = ScanBuff(unit)

        if seen == "yes" then
            holder.missingSince = nil

            if not holder.confirmed then
                holder.confirmed = true
                SaveHolder()
            end

            -- A buff read only moves the timer for a believable end time, never one in the past
            -- or later than the stone could last.
            if expires and math.abs(expires - holder.expires) > 2 and expires > GetTime()
                and expires <= holder.started + DURATION + 5 then
                holder.expires = expires
                left = expires - GetTime()
                SaveHolder()
            end
        elseif seen == "no" and holder.confirmed then
            -- Yours falls off when you die, so it only counts once you're back up. Short gaps,
            -- and the seconds after a loading screen, don't count either.
            if dead == true or GetTime() < settleUntil then
                holder.missingSince = nil
            else
                holder.missingSince = holder.missingSince or GetTime()

                if GetTime() - holder.missingSince >= MISSING_TIME then
                    if left > 5 then
                        Gone()
                    else
                        RanOut()
                    end

                    return
                end
            end
        end
    end

    if left <= 0 then
        if seen ~= "yes" or left < -15 then
            RanOut()
        end

        return
    end

    if left <= LOW and not holder.warnedLow then
        holder.warnedLow = true

        if Remind() then
            Glow(left)

            local soon = " runs out in " .. Words(left)

            if holder.self then
                Notify("Your Soulstone" .. soon .. ".", "Your Soulstone" .. soon, lite.colors.title, nil, "bell")
            else
                Notify("Your Soulstone on " .. holder.name .. soon .. ".", holder.name .. "'s Soulstone" .. soon,
                    lite.colors.title, nil, "bell")
            end
        end
    end
end

-- After a stone is used early, your cooldown keeps running. When it ends with a stone in
-- your bags and none up, say so. A stone that just ran out already said it.
local function WatchCooldown()
    local state = State()

    if state == "cooldown" then
        cooling = true
    elseif cooling and state == "ready" then
        if cooldownEnds and GetTime() < cooldownEnds - 1 then
            return
        end

        cooling = false

        if Remind() and not (ranOutAt and GetTime() - ranOutAt < GLOW_TIME) then
            Glow(GLOW_TIME)
            Notify("Your next Soulstone is ready.", "Your next Soulstone is ready", MAGENTA, nil, "horn")
        end
    elseif state ~= "cooldown" then
        cooling = false
    end
end

-- Finds a stone of yours already on someone: after a reload with no saved record, or after
-- losing track of one. Runs every few seconds out of combat while nothing is tracked.
local function Adopt()
    if holder then
        return
    end

    for _, unit in ipairs(GroupUnits()) do
        local seen, expires, confirmed = ScanBuff(unit)

        if seen == "yes" and expires and confirmed and expires > GetTime() + 1
            and ns.Bool(ns.Ask(UnitIsDeadOrGhost, unit)) ~= true then
            SetHolder(unit)
            holder.confirmed = true
            holder.expires = expires
            holder.started = expires - DURATION
            holder.warnedLow = expires - GetTime() <= LOW
            SaveHolder()
            return
        end
    end
end

-- The tooltip waits half a second, so passing over the icon doesn't pop it up.
local function Tooltip()
    if not icon:IsMouseOver() then
        return
    end

    GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Soulstone", lite.colors.title[1], lite.colors.title[2], lite.colors.title[3])
    local state = State()
    local muted = lite.colors.muted
    local text = lite.colors.text

    if state == "you" or state == "party" then
        if state == "you" then
            GameTooltip:AddLine("On you", VIOLET[1], VIOLET[2], VIOLET[3])
        else
            local color = ns.ClassColor(holder.class)
            GameTooltip:AddLine(holder.name, color[1], color[2], color[3])
        end

        GameTooltip:AddLine(Words(holder.expires - GetTime()) .. " left", text[1], text[2], text[3])

        if not found and Known() then
            GameTooltip:AddLine("Click to make your next one", muted[1], muted[2], muted[3])
        end
    elseif state == "ready" then
        GameTooltip:AddLine(ItemName(found.entry) .. " ready", text[1], text[2], text[3])
        GameTooltip:AddLine(InGroup() and "Click to pick who gets it" or "Click to put it on yourself",
            muted[1], muted[2], muted[3])
    elseif state == "cooldown" then
        GameTooltip:AddLine(ItemName(found.entry) .. " in your bags", text[1], text[2], text[3])
        GameTooltip:AddLine("Ready to use in " .. Words(CooldownLeft(found.entry)), muted[1], muted[2], muted[3])
    else
        GameTooltip:AddLine("No stone in your bags", text[1], text[2], text[3])

        if Known() then
            GameTooltip:AddLine("Click to make one", muted[1], muted[2], muted[3])
        else
            GameTooltip:AddLine("Create Soulstone is learned at level 18", muted[1], muted[2], muted[3])
        end
    end

    GameTooltip:AddLine("Shift-drag to move, Shift-scroll to resize", muted[1], muted[2], muted[3])
    GameTooltip:Show()
end

local function SetSize(value)
    local size = tonumber(value)

    if size then
        size = math.max(24, math.min(96, math.floor(size / 4 + 0.5) * 4))
        db.stoneSize = size
        Place()
    end

    if controls.size then
        controls.size:SetText(tostring(db.stoneSize))
    end
end

-- Shift + mouse wheel resizes the icon. The icon only takes the wheel while Shift is held,
-- so zooming the camera with the pointer over it still works.
local function WatchWheel()
    if not InCombatLockdown() then
        icon:EnableMouseWheel(IsShiftKeyDown() and icon:IsMouseOver() and true or false)
    end
end

local function BuildIcon()
    icon = CreateFrame("Button", "MaliShardsStone", UIParent, "SecureActionButtonTemplate")
    icon:SetFrameStrata("MEDIUM")
    icon:SetMovable(true)
    icon:SetClampedToScreen(true)
    icon:RegisterForDrag("LeftButton")
    icon:SetAttribute("shift-type1", "none")
    icon.glow = icon:CreateTexture(nil, "BACKGROUND", nil, 2)
    icon.glow:SetPoint("CENTER")
    icon.glow:SetTexture(MEDIA .. "stone\\glow")
    icon.glow:Hide()
    icon.square = icon:CreateTexture(nil, "BACKGROUND", nil, 1)
    icon.square:SetAllPoints()
    icon.square:SetTexture(MEDIA .. "stone\\square")
    icon.disk = icon:CreateTexture(nil, "ARTWORK", nil, 1)
    icon.disk:SetAllPoints()
    icon.halo = icon:CreateTexture(nil, "ARTWORK", nil, 2)
    icon.halo:SetAllPoints()
    icon.halo:SetTexture(MEDIA .. "stone\\halo")
    icon.line = icon:CreateTexture(nil, "ARTWORK", nil, 3)
    icon.line:SetAllPoints()
    icon.line:SetTexture(MEDIA .. "stone\\line")
    icon.cracks = icon:CreateTexture(nil, "ARTWORK", nil, 4)
    icon.cracks:SetAllPoints()
    icon.cracks:SetTexture(MEDIA .. "stone\\cracks")
    icon.cracks:SetVertexColor(SPARK[1], SPARK[2], SPARK[3])
    icon.cracks:Hide()
    icon.timer = icon:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    -- Stretched over the whole icon and centered both ways (Place nudges it): a self-sizing
    -- FontString pinned at CENTER drifts a pixel or two from rounding.
    icon.timer:SetJustifyH("CENTER")
    icon.timer:SetJustifyV("MIDDLE")
    icon.timer:SetTextColor(1, 1, 1)
    icon.timer:SetShadowColor(0.07, 0.03, 0.08, 1)
    icon.timer:SetShadowOffset(1, -1)

    -- The ring breathes on "Stone ready": one pulse every 2.4 seconds.
    local function Pulse(region, low, duration)
        local group = region:CreateAnimationGroup()
        group:SetLooping("BOUNCE")
        local fade = group:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(low)
        fade:SetDuration(duration)
        fade:SetSmoothing("IN_OUT")
        return group
    end

    icon.haloPulse = Pulse(icon.halo, 0.35, 1.2)
    icon.linePulse = Pulse(icon.line, 0.71, 1.2)
    icon.glowPulse = Pulse(icon.glow, 0.45, 1.2)

    -- No stone at all: a faster, deeper pulse, and lightning in the cracks. Each strike holds
    -- a quarter second, then fades over another. A double strike is a short flash that fades
    -- most of the way, then a full one. The next strike waits until the last fade is done.
    icon.haloAlarm = Pulse(icon.halo, 0.25, 0.8)
    icon.lineAlarm = Pulse(icon.line, 0.6, 0.8)
    icon.spark = CreateFrame("Frame", nil, icon)
    icon.spark:Hide()

    local function Strike(self, hold, fade, low)
        self.phase, self.time = "hold", 0
        self.hold, self.fade, self.low = hold, fade, low
        self.peak = 0.85 + math.random() * 0.15
        icon.cracks:SetAlpha(self.peak)
        icon.cracks:Show()
    end

    icon.spark:SetScript("OnShow", function(self)
        self.phase, self.time, self.wait, self.again = "wait", 0, 0.3, false
        icon.cracks:Hide()
    end)
    icon.spark:SetScript("OnUpdate", function(self, elapsed)
        self.time = self.time + elapsed

        if self.phase == "wait" then
            if self.time >= self.wait then
                self.again = math.random() < 0.35

                if self.again then
                    Strike(self, 0.12, 0.15, 0.2)
                else
                    Strike(self, 0.25, 0.25, 0)
                end
            end
        elseif self.phase == "hold" then
            if self.time >= self.hold then
                self.phase, self.time = "fade", 0
            end
        else
            local done = math.min(1, self.time / self.fade)
            icon.cracks:SetAlpha(self.peak * (1 - (1 - self.low) * done))

            if done >= 1 then
                if self.again then
                    self.again = false
                    Strike(self, 0.25, 0.25, 0)
                else
                    icon.cracks:Hide()
                    self.phase, self.time, self.wait = "wait", 0, 1 + math.random() * 2
                end
            end
        end
    end)

    icon:SetScript("OnDragStart", function(self)
        if IsShiftKeyDown() and not InCombatLockdown() then
            GameTooltip:Hide()
            self:StartMoving()
        end
    end)
    icon:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        local parentX, parentY = UIParent:GetCenter()
        db.stoneX = math.floor(x - parentX + 0.5)
        db.stoneY = math.floor(y - parentY + 0.5)
    end)
    icon:SetScript("PreClick", function(self)
        if self:GetAttribute("step") == "give" and not InGroup() and not (list and list.fake) then
            pendingUnit = { unit = "player", at = GetTime() }
        end
    end)
    icon:SetScript("PostClick", function()
        if IsShiftKeyDown() then
            return
        end

        glowUntil = 0
        Render()
    end)
    icon:SetScript("OnMouseWheel", function(_, delta)
        if IsShiftKeyDown() and not InCombatLockdown() then
            SetSize(db.stoneSize + (delta > 0 and 4 or -4))
        end
    end)
    icon:SetScript("OnEvent", WatchWheel)
    icon:SetScript("OnEnter", function(self)
        self:RegisterEvent("MODIFIER_STATE_CHANGED")
        WatchWheel()
        tipToken = tipToken + 1
        local token = tipToken
        C_Timer.After(0.5, function()
            if token == tipToken then
                Tooltip()
            end
        end)
    end)
    icon:SetScript("OnLeave", function(self)
        self:UnregisterEvent("MODIFIER_STATE_CHANGED")

        if not InCombatLockdown() then
            self:EnableMouseWheel(false)
        end

        tipToken = tipToken + 1
        GameTooltip:Hide()
    end)
end

local function Tick()
    Check()
    WatchCooldown()

    if not holder and not InCombatLockdown() and GetTime() >= nextAdopt then
        nextAdopt = GetTime() + ADOPT_EVERY
        Adopt()
    end

    local state = State()

    if state ~= lastState then
        lastState = state
        Arm()
    elseif icon and not InCombatLockdown()
        and (icon:GetAttribute("step") ~= Step() or icon:GetAttribute("cooling") ~= Cooling()) then
        Arm()
    end

    if list and list:IsShown() then
        PaintList()
    end

    Render()

    if icon and GameTooltip:IsOwned(icon) then
        Tooltip()
    end
end

-- Options: the Soulstone tab
local function SetTimer(value)
    local percent = tonumber((tostring(value):gsub("%%", "")))

    if percent then
        db.stoneTimer = math.max(60, math.min(180, math.floor(percent / 10 + 0.5) * 10))

        if icon then
            icon.timerSize = nil
            Render()
        end
    end

    controls.timer:SetText(db.stoneTimer .. "%")
end

function stone.Options(pages)
    local page = pages.soulstone
    controls.show = lite.Switch(page, "Show the icon", -40, function(on)
        db.stoneShow = on
        Place()
    end)
    controls.square = lite.Switch(page, "Square behind the icon", -64, function(on)
        db.stoneSquare = on
        Place()
    end)
    controls.remind = lite.Switch(page, "Remind me when it's low or gone", -88, function(on)
        db.stoneRemind = on
        Render()
    end)
    controls.raid = lite.Switch(page, "Show raid alerts", -112, function(on)
        db.raidAlerts = on
    end, "Only you can see these. They look like raid alerts, but nobody else gets them.")
    controls.sound = lite.Switch(page, "Play a sound with raid alerts", -136, function(on)
        db.alertSound = on
    end)

    local sizeLabel = lite.Text(page, 12)
    sizeLabel:SetPoint("TOPLEFT", 14, -170)
    sizeLabel:SetText("Icon size")
    controls.size = lite.Stepper(page, ns.layout.stepper, -164, function(step)
        SetSize(db.stoneSize + step * 4)
    end)
    controls.size:SetMaxLetters(2)
    controls.size:SetScript("OnEnterPressed", function(self)
        SetSize(self:GetText())
        self:ClearFocus()
    end)
    controls.size:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(db.stoneSize))
        self:ClearFocus()
    end)
    controls.size:HookScript("OnEditFocusLost", function(self)
        SetSize(self:GetText())
    end)

    local timerLabel = lite.Text(page, 12)
    timerLabel:SetPoint("TOPLEFT", 14, -206)
    timerLabel:SetText("Timer size")
    controls.timer = lite.Stepper(page, ns.layout.stepper, -200, function(step)
        SetTimer(db.stoneTimer + step * 10)
    end, "%")
    controls.timer:SetMaxLetters(3)
    controls.timer:SetScript("OnEnterPressed", function(self)
        SetTimer(self:GetText())
        self:ClearFocus()
    end)
    controls.timer:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(db.stoneTimer))
        self:ClearFocus()
    end)
    controls.timer:HookScript("OnEditFocusLost", function(self)
        SetTimer(self:GetText())
    end)

    lite.Button(page, "Reset position", ns.layout.half, ns.layout.right, -238, function()
        db.stoneX, db.stoneY = DEFAULT_X, DEFAULT_Y
        Place()
    end)

    page:HookScript("OnShow", function()
        controls.show:SetOn(db.stoneShow)
        controls.square:SetOn(db.stoneSquare)
        controls.remind:SetOn(db.stoneRemind)
        controls.raid:SetOn(db.raidAlerts)
        controls.sound:SetOn(db.alertSound)
        controls.size:SetText(tostring(db.stoneSize))
        controls.timer:SetText(db.stoneTimer .. "%")
    end)
end

-- /mshards stone: what the game lets the addon see, for testing on Forever.
local function ProbeText(name)
    local probe = ns.probes[name]

    if not probe then
        return "not seen yet"
    end

    return "out of combat " .. (probe.calm or "not seen yet") .. ", in combat " .. (probe.combat or "not seen yet")
end

function stone.Debug(raid)
    if not list then
        ns.Message("The Soulstone icon is only for warlocks.")
        return
    elseif InCombatLockdown() then
        ns.Message("Try the list test once combat ends.")
        return
    end

    local kind = raid and "raid" or "party"

    if list.fake == kind and list:IsShown() then
        list:Hide()
        return
    end

    list.fake = kind
    list:SetAttribute("first", 1)
    LayoutList()
    list:Show()
    list:Raise()

    if raid then
        ns.Message("A test raid with made-up players. Scroll it with the mouse wheel, in a fight too. "
            .. "Click a name or the icon to close it.")
    else
        ns.Message("A test with made-up players. Click a name or the icon to close it.")
    end
end

function stone.Report()
    ScanBags()
    local known = Known()
    ns.Message("Soulstone check:")
    print("  Create Soulstone: " .. (known and ("rank " .. known.rank .. " known (" .. known.create .. ")") or "not learned"))

    if found then
        local left = CooldownLeft(found.entry)
        print("  In your bags: " .. ItemName(found.entry) .. (left > 0 and (", ready in " .. Words(left)) or ", ready"))
    else
        print("  In your bags: none")
    end

    if holder then
        print("  Tracking: " .. (holder.self and "on you" or ("on " .. holder.name)) .. ", "
            .. Words(math.max(0, holder.expires - GetTime())) .. " left, buff "
            .. (holder.confirmed and "seen" or "not seen yet"))
    else
        print("  Tracking: nothing")
    end

    print("  Buffs: " .. ProbeText("buffs"))
    print("  Deaths: " .. ProbeText("deaths"))
    print("  Party zones: " .. ProbeText("zones"))
    print("  Party nearby: " .. ProbeText("range"))
    print("  Weapon stone and oil: " .. ProbeText("weapon"))
    print("  Your armor: " .. ProbeText("armor"))
    print("  Missed cooldown answers: " .. missedAnswers)
    print("  Cast target: " .. ProbeText("cast"))
    local first, last = UnitName("player")
    print("  Your name: " .. (Readable(first) and tostring(first) or "hidden")
        .. (Readable(last) and last and (" + " .. tostring(last)) or ""))
    print("  Raid alerts: " .. (ns.GameAlerts() and "the game's raid warning frame"
        or "MaliShards' own frame"))
end

-- Events
local events = CreateFrame("Frame")

function stone.Load(saved)
    db = saved
    db.stoneShow = db.stoneShow ~= false
    db.stoneSquare = db.stoneSquare == true
    db.stoneRemind = db.stoneRemind ~= false
    db.stoneFont = nil

    if type(db.stoneTimer) ~= "number" or db.stoneTimer < 60 or db.stoneTimer > 180 then
        db.stoneTimer = 100
    end

    if type(db.stoneSize) ~= "number" or db.stoneSize < 24 or db.stoneSize > 96 then
        db.stoneSize = 40
    end

    if type(db.stoneX) ~= "number" or type(db.stoneY) ~= "number" then
        db.stoneX, db.stoneY = DEFAULT_X, DEFAULT_Y
    end

    LoadHolder()
end

function stone.Login()
    if not IsWarlock() then
        return
    end

    BuildIcon()
    BuildList()
    ScanBags()
    Place()
    Arm()
    Adopt()

    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "BAG_UPDATE_COOLDOWN", "GROUP_ROSTER_UPDATE",
        "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED",
        "SPELLS_CHANGED", "CVAR_UPDATE", "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "PLAYER_ALIVE",
        "PLAYER_UNGHOST" }) do
        events:RegisterEvent(event)
    end

    ticker = CreateFrame("Frame")
    ticker.elapsed = 0
    ticker:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = self.elapsed + elapsed

        if self.elapsed >= 0.25 then
            self.elapsed = 0
            Tick()
        end
    end)
end

-- Who got the stone: who the game says the cast went to, then the name that was clicked, then
-- no target meaning you, then your target in the group, or you. A second report right after the
-- first, with nothing new to go on, changes nothing.
local function Applied(spellID)
    local clicked = pendingUnit and GetTime() - pendingUnit.at < 10 and pendingUnit.unit
    local said = pendingTarget
    local unit, name
    pendingUnit, pendingTarget = nil, nil

    if said and said ~= "" then
        unit = UnitFor({ name = said })
        name = not unit and said or nil
    elseif clicked then
        unit = clicked
    elseif said == "" then
        unit = "player"
    elseif lastApplied and GetTime() - lastApplied < 2 then
        return
    else
        unit = TargetInGroup() or "player"
    end

    lastApplied = GetTime()
    SetHolder(unit, name)
    holder.rank = BUFFS[spellID].rank

    if ns.Log then
        ns.Log("Soulstone cast: clicked " .. (clicked and ns.FullName(clicked) or "nobody") .. ", the game said "
            .. (said and said ~= "" and said or "nothing") .. ", it went to " .. holder.name)
    end
end

events:SetScript("OnEvent", function(self, event, unit, ...)
    if event == "UNIT_SPELLCAST_SENT" then
        local target, _, spellID = ...

        if unit == "player" and Readable(spellID) and BUFFS[spellID] then
            ns.Probe("cast", Readable(target))
            pendingTarget = Readable(target) and target or nil
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local _, spellID = ...

        if unit == "player" and Readable(spellID) and BUFFS[spellID] then
            Applied(spellID)
        end
    elseif event == "PLAYER_DEAD" then
        if holder and holder.self then
            holder.died = true
        end
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        -- Your own death and return are plain events, readable even in a fight. The buff
        -- falls off at death, so once you're up, your stone is spent: the icon moves on quietly.
        if holder and holder.self and holder.died and ns.Bool(ns.Ask(UnitIsGhost, "player")) ~= true then
            glowUntil = 0
            EndHolder()
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        settleUntil = GetTime() + SETTLE_TIME
        Refresh()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if placePending then
            Place()
        end

        -- The fight's clicks may have moved the step on, so line it up with your bags again.
        Refresh()
    else
        Refresh()

        if event == "GROUP_ROSTER_UPDATE" then
            Adopt()
        end
    end
end)
