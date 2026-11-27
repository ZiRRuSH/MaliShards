-- Constants
local addonName, ns = ...
local lite = ns.lite
local SHARD_ID = 6265
local MACRO_ICON = 136163
local MACRO_BODY = "/click MaliShardsDeleteButton"
local db, panel, capInput, minimapButton
local view = {}

-- Shards deleted since the bags last updated. WoW reports bag changes a moment after a
-- delete, so without this, fast inputs would see the old count and trim below the limit.
local pending = 0
local shardCount = 0

-- Messages
local function Message(text)
    print("|cffae77ffMaliShards:|r " .. text)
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
local function SetCap(value)
    local limit = tonumber(value)

    if not limit or limit < 0 or limit > 200 or limit ~= math.floor(limit) then
        Message("Enter a whole number from 0 to 200.")

        if capInput then
            capInput:SetText(tostring(db.max))
        end

        return
    end

    db.max = limit

    if capInput then
        capInput:SetText(tostring(limit))
    end

    Refresh()
end

-- Deletion. Returns true when a shard was deleted. Quiet calls (from trim as you play)
-- skip the chat messages.
local function Trim(quiet)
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

        if not quiet then
            Message("Deletion did not complete; the client may be restricting it.")
        end

        return false, "blocked"
    end

    pending = pending + 1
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

-- Trim as you play: every real key press or world click is an input WoW lets an addon
-- delete one item on. The key watcher passes each key straight on to the game.
local passive = { applyAfterCombat = false }

local function PassiveTrim(source)
    if not db or not db[source] or Excess() <= 0 then
        return
    end

    if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then
        return
    end

    local _, reason = Trim(true)

    if reason == "blocked" then
        db[source] = false
        passive.Apply()
        Message("The game blocked trimming on " .. (source == "trimOnKeys" and "key presses" or "world clicks")
            .. ", so that option is off. The Trim button and macro still work.")

        if passive.sync then
            passive.sync()
        end
    end
end

passive.keys = CreateFrame("Frame", nil, UIParent)
passive.keys:SetSize(1, 1)
passive.keys:SetPoint("TOPLEFT")
passive.keys:SetScript("OnKeyDown", function()
    PassiveTrim("trimOnKeys")
end)

function passive.Apply()
    if InCombatLockdown() then
        passive.applyAfterCombat = true
        return
    end

    passive.applyAfterCombat = false
    passive.keys:SetPropagateKeyboardInput(true)
    passive.keys:EnableKeyboard(db and db.trimOnKeys and true or false)
end

if WorldFrame then
    WorldFrame:HookScript("OnMouseDown", function()
        PassiveTrim("trimOnClicks")
    end)
end

local function SetPassive(source, enabled)
    db[source] = enabled and true or false
    passive.Apply()

    if passive.sync then
        passive.sync()
    end

    if InCombatLockdown() and source == "trimOnKeys" then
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
        SetCap(math.max(0, db.max - 1))
    end)
    capInput = lite.EditBox(panel, 52, 172, -108)
    capInput:SetNumeric(true)
    capInput:SetMaxLetters(3)
    capInput:SetText(tostring(db.max))
    capInput:SetScript("OnEnterPressed", function(self)
        SetCap(self:GetText())
        self:ClearFocus()
    end)
    capInput:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(db.max))
        self:ClearFocus()
    end)
    capInput:HookScript("OnEditFocusLost", function(self)
        SetCap(self:GetText())
    end)
    local more = lite.IconButton(panel, "chevron-right", 26, 12)
    more:SetPoint("TOPLEFT", 230, -108)
    more:SetScript("OnClick", function()
        SetCap(math.min(200, db.max + 1))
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

    passive.sync = function()
        keys:SetOn(db.trimOnKeys)
        clicks:SetOn(db.trimOnClicks)
    end

    panel:HookScript("OnShow", function()
        passive.sync()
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
    Message("/mshards - Open settings")
    Message("/mshards set N - Set maximum shards (0-200)")
    Message("/mshards status - Show shard count and maximum")
    Message("/mshards delete - Delete one excess shard")
    Message("/mshards keys - Turn trimming on key press on or off")
    Message("/mshards clicks - Turn trimming on world click on or off")
    Message("/mshards macro - Create the macro")
    Message("/mshards minimap - Show or hide the minimap icon")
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
    elseif command == "set" then
        SetCap(argument)
    elseif command == "delete" or command == "trim" then
        MaliShards_Delete()
    elseif command == "status" then
        Message((shardCount - pending) .. " carried; cap " .. db.max .. "; trim as you play: "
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
    else
        ShowHelp()
    end
end

-- Events
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == addonName then
        if type(MaliShardsDB) ~= "table" then
            MaliShardsDB = {}
        end

        db = MaliShardsDB
        local limit = tonumber(db.max)

        if not limit or limit < 0 or limit > 200 or limit ~= math.floor(limit) then
            limit = 16
        end

        db.max = limit

        if type(db.angle) ~= "number" then
            db.angle = 220
        end

        db.trimOnKeys = db.trimOnKeys ~= false
        db.trimOnClicks = db.trimOnClicks ~= false
    elseif event == "PLAYER_LOGIN" and db then
        BuildUI()
        UpdateCount()
        passive.Apply()
        Message("Loaded. /mshards help to list commands.")

        if not db.macroOffered then
            db.macroOffered = true
            EnsureMacro(true)
        end
    elseif event == "PLAYER_REGEN_ENABLED" and passive.applyAfterCombat then
        passive.Apply()
    elseif event == "BAG_UPDATE_DELAYED" then
        UpdateCount()
    end
end)
