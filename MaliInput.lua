-- MaliInput 2: one shared watcher for actions that need a real key press or world click.
-- Every Mali addon that acts as you play bundles this file. The newest copy loaded runs
-- for all of them, so each input does at most one protected action across the family.
local _, ns = ...
local VERSION = 2

local lib = MaliInput

if type(lib) == "table" and (lib.version or 0) >= VERSION then
    ns.input = lib
    return
end

lib = type(lib) == "table" and lib or {}
MaliInput = lib
ns.input = lib
lib.version = VERSION
lib.tasks = lib.tasks or {}
lib.order = lib.order or {}
lib.last = lib.last or 0

local function InCombat()
    if InCombatLockdown() then
        return true
    end

    local combat = UnitAffectingCombat("player")

    if type(issecretvalue) == "function" and issecretvalue(combat) then
        return true
    end

    return combat and true or false
end

local function Busy()
    if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then
        return true
    end

    return GetCursorInfo() ~= nil
end

-- One addon's error must not cost the others their turn, so errors go to the game's
-- handler and dispatch carries on.
local function Try(fn, ...)
    local ok, result = pcall(fn, ...)

    if not ok then
        geterrorhandler()(result)
        return nil, true
    end

    return result, false
end

-- Tasks take turns, starting after the one that acted last, so one busy task can't
-- starve the others. A task's act returns true when it spent the input. An error in
-- act counts as spent, since the action may already have happened.
function lib.Dispatch(source)
    local count = #lib.order

    if count == 0 or InCombat() or Busy() then
        return
    end

    for step = 1, count do
        local index = (lib.last + step - 1) % count + 1
        local task = lib.tasks[lib.order[index]]

        if task and task[source] and Try(task.ready) then
            local used, broke = Try(task.act, source)

            if used or broke then
                lib.last = index
                return
            end
        end
    end
end

-- Keyboard watching is protected in combat, so changes made then wait for it to end.
function lib.Apply()
    if InCombatLockdown() then
        lib.applyAfterCombat = true
        return false
    end

    lib.applyAfterCombat = false
    local wanted = false

    for _, id in ipairs(lib.order) do
        if lib.tasks[id].keys then
            wanted = true
            break
        end
    end

    lib.keys:SetPropagateKeyboardInput(true)
    lib.keys:EnableKeyboard(wanted)
    return true
end

function lib.Register(id, task)
    assert(type(task) == "table" and type(task.ready) == "function" and type(task.act) == "function",
        "MaliInput.Register needs a task with ready and act functions")

    if not lib.tasks[id] then
        table.insert(lib.order, id)
    end

    task.keys = task.keys and true or false
    task.clicks = task.clicks and true or false
    lib.tasks[id] = task
    return lib.Apply()
end

function lib.Set(id, source, enabled)
    local task = lib.tasks[id]

    if not task then
        return false
    end

    task[source] = enabled and true or false

    if source == "keys" then
        return lib.Apply()
    end

    return true
end

lib.keys = lib.keys or CreateFrame("Frame", nil, UIParent)
lib.keys:SetSize(1, 1)
lib.keys:SetPoint("TOPLEFT")
lib.keys:SetScript("OnKeyDown", function()
    lib.Dispatch("keys")
end)

lib.events = lib.events or CreateFrame("Frame")
lib.events:RegisterEvent("PLAYER_REGEN_ENABLED")
lib.events:SetScript("OnEvent", function()
    if lib.applyAfterCombat then
        lib.Apply()
    end
end)

-- A hook can't be removed, so it looks up Dispatch each time and newer copies take over.
if not lib.hooked and WorldFrame then
    lib.hooked = true
    WorldFrame:HookScript("OnMouseDown", function()
        lib.Dispatch("clicks")
    end)
end
