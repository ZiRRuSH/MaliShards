-- The Summoning Grimoire: everybody in your group who isn't near you, and where they are.
-- A click on a name targets them and starts Ritual of Summoning. Names drop off on their own
-- once people show up, so the list never reads chat.
local _, ns = ...
local lite = ns.lite
local summons = {}
ns.summons = summons
table.insert(ns.modules, summons)

local RITUAL = 698
local WIDTH = 240
local MAX_ROWS = 10
local ROW_TOP = -48
local CIRCLE = 176
local MEDIA = "Interface\\AddOns\\MaliShards\\media\\"
local TITLE_FONT = MEDIA .. "GrenzeGotisch-Medium.ttf"
local ASK = "Anyone need a summon?"
local ASK_GAP = 5
local REFRESH = 1

local db, panel
local mock
local askedAt = -ASK_GAP
local waiting = false

-- /mshards debug summons: made-up players for checking the window, solo, with two who share
-- a first name and a long name next to a long place. Clicks don't target or cast anything; a
-- clicked name "arrives" three seconds later.
local MOCK = {
    { first = "Brakka", last = "Ironfist", class = "WARRIOR", where = "Stormwind City" },
    { first = "Aldric", last = "Vane", class = "PRIEST", where = "summoning" },
    { first = "Aldric", last = "Vesper", class = "PRIEST", where = "Duskwood" },
    { first = "Maximilianus", last = "Stormwhisper", class = "MAGE", where = "Stranglethorn Vale" },
}

local EDGE = { 0x5a / 255, 0x35 / 255, 0x76 / 255 }

local function Readable(value)
    return value ~= nil and not ns.IsSecret(value)
end

local function InGroup()
    return ns.Bool(IsInGroup()) == true
end

local function Channel()
    local instance = LE_PARTY_CATEGORY_INSTANCE and ns.Bool(IsInGroup(LE_PARTY_CATEGORY_INSTANCE))
    local home = LE_PARTY_CATEGORY_HOME and ns.Bool(IsInGroup(LE_PARTY_CATEGORY_HOME))

    if instance and not home then
        return "INSTANCE_CHAT"
    elseif ns.Bool(IsInRaid()) then
        return "RAID"
    end

    return "PARTY"
end

local function RitualName()
    if not (IsPlayerSpell and IsPlayerSpell(RITUAL)) then
        return nil
    end

    local name

    if C_Spell and C_Spell.GetSpellName then
        name = C_Spell.GetSpellName(RITUAL)
    elseif GetSpellInfo then
        name = GetSpellInfo(RITUAL)
    end

    return Readable(name) and name or nil
end

local function GroupUnits()
    local units = {}
    local raid = ns.Bool(IsInRaid())

    for i = 1, raid and 40 or 4 do
        units[#units + 1] = (raid and "raid" or "party") .. i
    end

    return units
end

-- true once they're close enough for the game to draw them, false when not, nil when it won't
-- say. UnitInRange is always secret on Forever.
local function Nearby(unit)
    local visible = ns.Bool(ns.Ask(UnitIsVisible, unit))
    ns.Probe("range", visible ~= nil)
    return visible
end

-- The map the game has for them, or the raid roster's zone, or nothing. Some dungeons have
-- no map, so a blank is normal there.
local function Where(unit)
    local map = C_Map and C_Map.GetBestMapForUnit and ns.Ask(C_Map.GetBestMapForUnit, unit)

    if Readable(map) then
        local info = ns.Ask(C_Map.GetMapInfo, map)

        if type(info) == "table" and Readable(info.name) and info.name ~= "" then
            ns.Probe("zones", true)
            return info.name
        end
    end

    local index = tonumber(unit:match("^raid(%d+)$"))

    if index and GetRaidRosterInfo then
        local zone = select(7, ns.Ask(GetRaidRosterInfo, index))

        if Readable(zone) and zone ~= "" then
            ns.Probe("zones", true)
            return zone
        end
    end

    ns.Probe("zones", false)
    return ""
end

local function Summoning(unit)
    local has = C_IncomingSummon and C_IncomingSummon.HasIncomingSummon
    return ns.Bool(ns.Ask(has, unit)) == true
end

-- Everybody to list: in your group, online, and not near you.
local function Missing()
    if mock then
        return mock
    end

    local list = {}

    if not InGroup() then
        return list
    end

    for _, unit in ipairs(GroupUnits()) do
        if ns.Bool(UnitExists(unit)) and ns.Bool(UnitIsUnit(unit, "player")) ~= true
            and ns.Bool(ns.Ask(UnitIsConnected, unit)) ~= false and Nearby(unit) == false then
            local _, class = UnitClass(unit)
            local first, last = UnitName(unit)
            first = Readable(first) and first ~= "" and first or "Someone"
            last = Readable(last) and last ~= "" and last or nil
            list[#list + 1] = {
                unit = unit,
                name = ns.FullName(unit) or first,
                first = first,
                last = last,
                class = Readable(class) and class or nil,
                where = Summoning(unit) and "summoning" or Where(unit),
            }
        end
    end

    return list
end

local function Letters(text)
    local letters = {}

    for letter in text:gmatch("[\1-\127\194-\244][\128-\191]*") do
        letters[#letters + 1] = letter
    end

    return letters
end

-- First names only, so a name and a place fit side by side. People who share a first name get
-- as much of their last name as tells them apart: "Aldric V." and "Aldric M.", or "Aldric Va."
-- and "Aldric Ve.". Only what shows; the click still goes to that exact person.
local function ShortNames(list)
    local byFirst = {}

    for _, entry in ipairs(list) do
        byFirst[entry.first] = byFirst[entry.first] or {}
        table.insert(byFirst[entry.first], entry)
    end

    for first, group in pairs(byFirst) do
        for _, entry in ipairs(group) do
            entry.short = first
            local letters = #group > 1 and entry.last and Letters(entry.last) or {}

            for count = 1, #letters do
                local start = table.concat(letters, "", 1, count)
                local shared = false

                for _, other in ipairs(group) do
                    if other ~= entry and other.last and other.last:sub(1, #start) == start then
                        shared = true
                    end
                end

                entry.short = first .. " " .. start .. (count < #letters and "." or "")

                if not shared then
                    break
                end
            end
        end
    end
end

-- The circle stays one size, centered on the window, and is cut off inside the
-- edge when the list is short.
local function PlaceCircle(height)
    local center, half = -height / 2, CIRCLE / 2
    local high = math.min(center + half, -2)
    local low = math.max(center - half, 2 - height)

    if high <= low then
        panel.circle:Hide()
        return
    end

    panel.circle:ClearAllPoints()
    panel.circle:SetPoint("TOP", panel, "TOP", 0, high)
    panel.circle:SetSize(CIRCLE, high - low)
    panel.circle:SetTexCoord(0, 1, (center + half - high) / CIRCLE, (center + half - low) / CIRCLE)
    panel.circle:Show()
end

-- The panel. Rows are secure, so they only change out of a fight, and they hold still while
-- the mouse is over the list so a name can't slide out from under a click, unless the wheel
-- moved them. More than 10 scroll with the wheel.
local function Layout(scrolled)
    if not panel or not panel:IsShown() then
        return
    end

    if InCombatLockdown() or (panel:IsMouseOver() and not scrolled) then
        waiting = true
        return
    end

    waiting = false

    if mock then
        for i = #mock, 1, -1 do
            if mock[i].arriveAt and GetTime() >= mock[i].arriveAt then
                table.remove(mock, i)
            end
        end

        if #mock == 0 then
            mock = nil
        end
    end

    local list = Missing()
    local ritual = RitualName()
    ShortNames(list)
    local y = ROW_TOP
    local scrolls = #list > MAX_ROWS
    panel.first = math.max(1, math.min(panel.first or 1, #list - MAX_ROWS + 1))

    for i, row in ipairs(panel.rows) do
        local entry = list[panel.first + i - 1]

        if entry then
            local color = ns.ClassColor(entry.class)
            row.label:SetText(entry.short or entry.name)
            row.label:SetTextColor(color[1], color[2], color[3])
            row.tag:SetText(entry.where or "")

            if entry.mock then
                row:SetAttribute("type1", nil)
            elseif ritual then
                row:SetAttribute("type1", "macro")
                row:SetAttribute("macrotext1", "/target " .. entry.unit .. "\n/cast " .. ritual)
            else
                row:SetAttribute("type1", "target")
                row:SetAttribute("unit1", entry.unit)
            end

            ns.SecureClicks(row)
            row.entry = entry
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 5, y)
            row:SetPoint("TOPRIGHT", scrolls and -12 or -5, y)
            row:Show()
            y = y - 26
        else
            row:Hide()
            row.entry = nil
        end
    end

    local note

    if #list == 0 then
        note = (InGroup() or mock) and "Everybody's here." or "You're not in a group."
    end

    panel.note:SetShown(note ~= nil)

    if note then
        panel.note:SetText(note)
        panel.note:ClearAllPoints()
        panel.note:SetPoint("TOPLEFT", 14, y - 8)
        y = y - 30
    end

    panel.ask:SetEnabled(InGroup())
    panel:SetHeight(-y + 11)
    PlaceCircle(-y + 11)
    panel.bar:Set(panel.first, MAX_ROWS, #list)
end

local function Ask()
    if not InGroup() then
        ns.Message("Join a group first.")
        return
    elseif GetTime() - askedAt < ASK_GAP then
        return
    end

    askedAt = GetTime()

    if not pcall(SendChatMessage, ASK, Channel()) then
        ns.Message("Couldn't ask your group.")
    end
end

local function SavePosition(self)
    self:StopMovingOrSizing()
    local x, y = self:GetCenter()
    local parentX, parentY = UIParent:GetCenter()
    db.summonX = math.floor(x - parentX + 0.5)
    db.summonY = math.floor(y - parentY + 0.5)
end

-- The spellbook look: a dark page with a faint summoning circle behind the names, a thicker
-- edge with a metal corner in each corner, and the title in Grenze Gotisch. The edge and corners
-- sit on a layer above the rows, so a lit row stays inside them.
local function Edges()
    local size = 2 * lite.Pixel(panel)
    panel.edges.top:SetHeight(size)
    panel.edges.bottom:SetHeight(size)
    panel.edges.left:SetWidth(size)
    panel.edges.right:SetWidth(size)
end

local function Dress()
    local page = panel:CreateTexture(nil, "BACKGROUND", nil, -8)
    page:SetAllPoints()
    page:SetTexture(MEDIA .. "grimoire\\page")
    panel.circle = panel:CreateTexture(nil, "BACKGROUND", nil, -7)
    panel.circle:SetTexture(MEDIA .. "grimoire\\circle")
    panel.circle:SetAlpha(0.17)

    panel.trim = CreateFrame("Frame", nil, panel)
    panel.trim:SetAllPoints()
    panel.trim:SetFrameLevel(panel:GetFrameLevel() + 6)
    panel.edges = {}

    for _, side in ipairs({ "top", "bottom", "left", "right" }) do
        panel.edges[side] = panel.trim:CreateTexture(nil, "BORDER")
        panel.edges[side]:SetColorTexture(EDGE[1], EDGE[2], EDGE[3], 1)
    end

    panel.edges.top:SetPoint("TOPLEFT")
    panel.edges.top:SetPoint("TOPRIGHT")
    panel.edges.bottom:SetPoint("BOTTOMLEFT")
    panel.edges.bottom:SetPoint("BOTTOMRIGHT")
    panel.edges.left:SetPoint("TOPLEFT")
    panel.edges.left:SetPoint("BOTTOMLEFT")
    panel.edges.right:SetPoint("TOPRIGHT")
    panel.edges.right:SetPoint("BOTTOMRIGHT")
    Edges()
    panel:HookScript("OnShow", Edges)

    panel.corners = {}

    for _, corner in ipairs({ { "TOPLEFT", 2, -2, 0, 1, 0, 1 }, { "TOPRIGHT", -2, -2, 1, 0, 0, 1 },
        { "BOTTOMLEFT", 2, 2, 0, 1, 1, 0 }, { "BOTTOMRIGHT", -2, 2, 1, 0, 1, 0 } }) do
        local texture = panel.trim:CreateTexture(nil, "ARTWORK")
        texture:SetSize(26, 26)
        texture:SetPoint(corner[1], corner[2], corner[3])
        texture:SetTexture(MEDIA .. "grimoire\\corner")
        texture:SetTexCoord(corner[4], corner[5], corner[6], corner[7])
        panel.corners[#panel.corners + 1] = texture
    end

    panel.divider = panel:CreateTexture(nil, "ARTWORK")
    panel.divider:SetSize(212, 10)
    panel.divider:SetPoint("TOP", 0, -32)
    panel.divider:SetTexture(MEDIA .. "grimoire\\divider")
    panel.divider:SetTexCoord(0, 424 / 512, 0, 20 / 32)

    panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.title:SetFont(TITLE_FONT, 18, "")

    if not panel.title:GetFont() then
        lite.Font(panel.title, 16)
    end

    local color = lite.colors.title
    panel.title:SetTextColor(color[1], color[2], color[3])
    panel.title:SetPoint("LEFT", panel, "TOPLEFT", 23, -19)
    panel.title:SetText("Summoning Grimoire")
end

local function Build()
    panel = CreateFrame("Frame", "MaliShardsSummons", UIParent)
    panel:SetSize(WIDTH, 80)
    panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", function(self)
        if not InCombatLockdown() then
            self:StartMoving()
        end
    end)
    panel:SetScript("OnDragStop", SavePosition)
    panel:SetToplevel(true)
    Dress()
    local close = lite.IconButton(panel, "close", 22, 11, false)
    close:SetPoint("TOPRIGHT", -13, -8)
    close:SetScript("OnClick", function() summons.Toggle() end)
    panel.close = close

    panel.ask = lite.IconButton(panel, "chat", 20, 12, true)
    panel.ask:SetPoint("RIGHT", close, "LEFT", -1, 0)
    panel.ask:SetScript("OnClick", Ask)
    panel.ask:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Ask your group")
        local muted = lite.colors.muted
        GameTooltip:AddLine('Posts "' .. ASK .. '" in group chat.', muted[1], muted[2], muted[3])
        GameTooltip:Show()
    end)
    panel.ask:HookScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    panel.note = lite.Text(panel, 12, lite.colors.muted)
    panel.bar = ns.ScrollBar(panel, ROW_TOP - 2, 26)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta)
        if not InCombatLockdown() then
            panel.first = (panel.first or 1) - delta
            Layout(true)
        end
    end)
    panel.rows = {}

    for i = 1, MAX_ROWS do
        local row = lite.ListRow(panel, "SecureActionButtonTemplate", true)
        local lit = lite.colors.selected
        row.fill:SetColorTexture(lit[1], lit[2], lit[3], 0.55)
        row.tag:ClearAllPoints()
        row.tag:SetPoint("RIGHT", -8, 0)
        row.label:ClearAllPoints()
        row.label:SetPoint("LEFT", 8, 0)
        row.label:SetPoint("RIGHT", row.tag, "LEFT", -8, 0)
        lite.Tip(row, function(tip, self)
            local entry = self.entry

            if not entry then
                return false
            end

            local color = ns.ClassColor(entry.class)
            tip:AddLine(entry.name, color[1], color[2], color[3])
            ns.TooltipClick("Click", (entry.mock or RitualName()) and "summon" or "target")
        end)
        row:SetScript("PostClick", function(self)
            local entry = self.entry

            if entry and entry.mock and not entry.arriveAt then
                entry.where = "summoning"
                entry.arriveAt = GetTime() + 3
                self.tag:SetText("summoning")
            end
        end)
        row:Hide()
        panel.rows[i] = row
    end

    panel.elapsed = 0
    panel:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = self.elapsed + elapsed

        if self.elapsed >= REFRESH then
            self.elapsed = 0
            Layout()
        end
    end)
    panel:Hide()
end

function summons.Toggle(anchor)
    if not panel then
        Build()
    end

    if InCombatLockdown() then
        ns.Message("The Summoning Grimoire opens and closes once combat ends.")
        return
    end

    if panel:IsShown() then
        panel:Hide()
        return
    end

    panel:ClearAllPoints()

    if db.summonX then
        panel:SetPoint("CENTER", UIParent, "CENTER", db.summonX, db.summonY)
    elseif anchor then
        panel:SetPoint("TOPRIGHT", anchor, "BOTTOMLEFT", 4, 4)
    else
        panel:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end

    panel:Show()
    panel:Raise()
    Layout()
end

function summons.Debug()
    if InCombatLockdown() then
        ns.Message("Try the summon test once combat ends.")
        return
    end

    if mock then
        mock = nil
    else
        mock = {}

        for _, person in ipairs(MOCK) do
            mock[#mock + 1] = { name = person.first .. " " .. person.last, first = person.first, last = person.last,
                class = person.class, where = person.where, mock = true }
        end

        ns.Message("Summon test: four made-up players. Click one to watch it arrive. Run it again to clear.")
    end

    if mock and (not panel or not panel:IsShown()) then
        summons.Toggle()
    else
        Layout()
    end
end

-- Events
local events = CreateFrame("Frame")

function summons.Load(saved)
    db = saved
    db.summonMessage = nil

    if type(db.summonX) ~= "number" or type(db.summonY) ~= "number" then
        db.summonX, db.summonY = nil, nil
    end
end

function summons.Login()
    events:RegisterEvent("GROUP_ROSTER_UPDATE")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_REGEN_DISABLED")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
end

-- The rows are secure, so the window doesn't jump to the front on a click during a fight:
-- that would reorder them. Coming forward goes back on once the fight ends.
events:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_REGEN_DISABLED" then
        if panel and not InCombatLockdown() then
            panel:SetToplevel(false)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if panel then
            panel:SetToplevel(true)
        end

        if waiting then
            Layout()
        end
    else
        Layout()
    end
end)
