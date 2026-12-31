-- Weapon stones, oils, Demon Armor and the Healthstone: quiet reminders, and icons you can
-- click when something's gone or about to run out.
local _, ns = ...
local lite = ns.lite
local buffs = {}
ns.buffs = buffs
table.insert(ns.modules, buffs)

local LOW = 300
local SOON = 480
local WATCH = 5
local ARMOR_TIME = 1800
local SETTLE_TIME = 5
local TOLD_TIME = 30
local WEAPON_SLOT = 16
local TIMER_FONT = "Interface\\AddOns\\MaliShards\\media\\Inter-Bold.ttf"
local GLOW = "Interface\\AddOns\\MaliShards\\media\\buffs\\glow"
local ROUND = "Interface\\AddOns\\MaliShards\\media\\buffs\\round"
local MAIN_HAND = Enum and Enum.WeaponSlot and Enum.WeaponSlot.MainHand or 0
local TEMPORARY, IMBUE = 2, 3
local DEFAULT_X, DEFAULT_Y = -200, -180

-- Each stone: the item, the spell that makes it, and the enchant it leaves on your weapon.
local STONES = {
    { kind = "spell", name = "Spellstone", item = 5522, create = 2362, enchant = 8059 },
    { kind = "spell", name = "Spellstone", item = 13602, create = 17727, enchant = 8060 },
    { kind = "spell", name = "Spellstone", item = 13603, create = 17728, enchant = 8061 },
    { kind = "fire", name = "Firestone", item = 1254, create = 6366, enchant = 1803 },
    { kind = "fire", name = "Firestone", item = 13699, create = 17951, enchant = 1823 },
    { kind = "fire", name = "Firestone", item = 13700, create = 17952, enchant = 1824 },
    { kind = "fire", name = "Firestone", item = 13701, create = 17953, enchant = 1825 },
}

-- Oils, best first in each kind, with the level each one needs. Blessed Wizard Oil is for
-- undead, so it's only picked when it was the one on last, or when it's all you have.
local OILS = {
    { kind = "wizard", name = "Brilliant Wizard Oil", item = 20749, spell = 25122, enchant = 2628, level = 45 },
    { kind = "wizard", name = "Wizard Oil", item = 20750, spell = 25121, enchant = 2627, level = 40 },
    { kind = "wizard", name = "Lesser Wizard Oil", item = 20746, spell = 25119, enchant = 2626, level = 30 },
    { kind = "wizard", name = "Lesser Wizard Oil", item = 287979, spell = 25119, enchant = 2626, level = 1 },
    { kind = "wizard", name = "Minor Wizard Oil", item = 20744, spell = 25117, enchant = 2623, level = 5 },
    { kind = "mana", name = "Brilliant Mana Oil", item = 20748, spell = 25123, enchant = 2629, level = 45 },
    { kind = "mana", name = "Lesser Mana Oil", item = 20747, spell = 25120, enchant = 2625, level = 40 },
    { kind = "mana", name = "Minor Mana Oil", item = 20745, spell = 25118, enchant = 2624, level = 20 },
    { kind = "blessed", name = "Blessed Wizard Oil", item = 23123, spell = 28898, enchant = 2685, level = 50 },
}

-- Armor, best first. All of them last 30 minutes and fall off when you die.
local ARMORS = {
    { spell = 403619, name = "Fel Armor" },
    { spell = 11735, name = "Demon Armor" },
    { spell = 11734, name = "Demon Armor" },
    { spell = 11733, name = "Demon Armor" },
    { spell = 1086, name = "Demon Armor" },
    { spell = 706, name = "Demon Armor" },
    { spell = 696, name = "Demon Skin" },
    { spell = 687, name = "Demon Skin" },
}

-- Create Healthstone, best rank first, and every Healthstone there is (talents make their own).
local HEALTH_SPELLS = { 11730, 11729, 5699, 6202, 6201 }
local HEALTHSTONES = {}

for _, id in ipairs({ 5509, 5510, 5511, 5512, 9421, 19004, 19005, 19006, 19007, 19008, 19009, 19010, 19011,
    19012, 19013 }) do
    HEALTHSTONES[id] = true
end

local STONE_BY_ENCHANT, STONE_BY_ITEM, OIL_BY_ITEM, OIL_BY_SPELL, OIL_KIND, ARMOR_BY_SPELL = {}, {}, {}, {}, {}, {}
local ranks = {}

for _, entry in ipairs(STONES) do
    ranks[entry.kind] = (ranks[entry.kind] or 0) + 1
    entry.rank = ranks[entry.kind]
    STONE_BY_ENCHANT[entry.enchant] = entry
    STONE_BY_ITEM[entry.item] = entry
end

for _, oil in ipairs(OILS) do
    OIL_BY_ITEM[oil.item] = oil
    OIL_BY_SPELL[oil.spell] = OIL_BY_SPELL[oil.spell] or oil
    OIL_KIND[oil.enchant] = oil.kind
end

for _, entry in ipairs(ARMORS) do
    ARMOR_BY_SPELL[entry.spell] = entry
end

local function hex(value)
    return { tonumber(value:sub(2, 3), 16) / 255, tonumber(value:sub(4, 5), 16) / 255,
        tonumber(value:sub(6, 7), 16) / 255 }
end

local MAGENTA = hex("#ff3fae")
local VIOLET = hex("#b06cff")
local ORDER = { "stone", "oil", "armor", "health" }
local TIMED = { "stone", "oil", "armor" }

-- In a fight the stone icon can't look in your bags, so it takes turns: make one, then put it
-- on. A fight that starts with a stone in your bags stays on putting it on.
local STONE_PRE = [[
    if IsShiftKeyDown() then
        return false
    end

    local step = self:GetAttribute("step")

    if step == "make" then
        self:SetAttribute("type", "spell")
        return nil, "made"
    elseif step == "give" then
        self:SetAttribute("type", "item")
        return nil, "used"
    end

    return false
]]

local STONE_POST = [[
    if message == "made" then
        self:SetAttribute("step", "give")
    elseif not self:GetAttribute("sticky") then
        self:SetAttribute("step", "make")
    end
]]

local db, group, ticker
local buttons = {}
local weapon = { stone = {}, oil = {}, readable = false, known = false }
local armor = {}
local bags = { stones = {}, oils = {}, health = false }
local settleUntil, checkAt, visit = 0, nil, nil
local adjusting = false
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

local function Known(spell)
    local known = IsPlayerSpell or IsSpellKnown
    return known and known(spell) and true or false
end

local function Dead()
    return ns.Bool(ns.Ask(UnitIsDeadOrGhost, "player")) == true
end

-- What's on your main hand: the stone and the oil, each with the seconds left, and whether
-- the game answered at all. timeLeft comes in milliseconds.
local function ReadWeapon()
    local get = C_Item and C_Item.GetWeaponEnchantInfo
    local list = get and ns.Ask(get, MAIN_HAND)

    if type(list) ~= "table" then
        ns.Probe("weapon", false)
        return nil, nil, false
    end

    local stone, oil

    for _, info in ipairs(list) do
        if type(info) ~= "table" or ns.IsSecret(info.hasEnchant) or ns.IsSecret(info.enchantType)
            or ns.IsSecret(info.enchantID) or ns.IsSecret(info.timeLeft) then
            ns.Probe("weapon", false)
            return nil, nil, false
        end

        if info.hasEnchant and type(info.timeLeft) == "number" then
            local seen = { enchant = info.enchantID, left = info.timeLeft / 1000 }

            if info.enchantType == IMBUE and STONE_BY_ENCHANT[info.enchantID] then
                stone = seen
            elseif info.enchantType == TEMPORARY then
                oil = seen
            end
        end
    end

    ns.Probe("weapon", true)
    return stone, oil, true
end

-- "on" with the armor and its end time, "off", or nil when the game won't say.
local function ReadArmor()
    if ns.AurasLocked() then
        ns.Probe("armor", false)
        return nil
    end

    local hidden, seen = 0, 0

    for index = 1, 40 do
        local spellID, expires = ns.Buff("player", index)

        if spellID == nil then
            break
        elseif spellID == false then
            hidden = hidden + 1
        elseif ARMOR_BY_SPELL[spellID] then
            ns.Probe("armor", true)
            return "on", ARMOR_BY_SPELL[spellID], Readable(expires) and expires > 0 and expires or nil
        else
            seen = seen + 1
        end
    end

    -- A hidden buff doesn't hide the rest. It only stays unknown when nothing could be read,
    -- or the armor was on and could be the hidden one.
    ns.Probe("armor", hidden == 0)

    if hidden > 0 and (seen == 0 or armor.on) then
        return nil
    end

    return "off"
end

local function ScanBags()
    local stones, oils, health = {}, {}, false
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4

    for bag = 0, lastBag do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            local entry = id and STONE_BY_ITEM[id]

            if entry then
                local best = stones[entry.kind]

                if not best or entry.rank > best.entry.rank then
                    stones[entry.kind] = { entry = entry, bag = bag, slot = slot }
                end
            elseif id and OIL_BY_ITEM[id] and not oils[id] then
                oils[id] = { bag = bag, slot = slot }
            elseif id and HEALTHSTONES[id] then
                health = true
            end
        end
    end

    bags.stones, bags.oils, bags.health = stones, oils, health
end

local function KnownStone(kind)
    for i = #STONES, 1, -1 do
        local entry = STONES[i]

        if entry.kind == kind and Known(entry.create) then
            return entry
        end
    end
end

-- The stone the icon makes or uses: the kind that was on last (Spellstone if there's no
-- telling), or the other kind when you can't make that one yet.
local function StoneChoice()
    local first = db.buffLastStone == "fire" and "fire" or "spell"
    local second = first == "fire" and "spell" or "fire"

    for _, kind in ipairs({ first, second }) do
        local inBags, known = bags.stones[kind], KnownStone(kind)

        if inBags or known then
            return kind, inBags, known
        end
    end
end

local function OilReady(oil)
    local level = UnitLevel("player")
    return Readable(level) and level >= oil.level and bags.oils[oil.item] ~= nil
end

-- The oil a click uses: the best you have of the kind that was on last (wizard and mana oils do
-- different jobs), then the best of anything, wizard first.
local function OilChoice()
    local last = db.buffLastOil
    local kind = last and OIL_KIND[last]

    for _, oil in ipairs(OILS) do
        if kind and oil.kind == kind and OilReady(oil) then
            return oil
        end
    end

    for _, oil in ipairs(OILS) do
        if OilReady(oil) then
            return oil
        end
    end
end

local function KnownArmor()
    for _, entry in ipairs(ARMORS) do
        if Known(entry.spell) then
            return entry
        end
    end
end

local function KnownHealth()
    for _, spell in ipairs(HEALTH_SPELLS) do
        if Known(spell) then
            return spell
        end
    end
end

-- Reminders here are quiet: one chat line, no raid alert and no sound. Demon Armor is the one
-- exception, with a short raid alert at 5 minutes and when it's gone.
local function Line(text)
    ns.Message(text .. ".")
end

-- The two oil lines no icon comes up for get a color of their own and the game's whisper sound,
-- so they're not missed: the last charge, and running out with none left.
local PEACH_TEXT, MAGENTA_TEXT = "f2b48c", "ff3fae"

local function Notice(text, color)
    ns.Message("|cff" .. color .. text .. ".|r")
    PlaySound(SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081)
end

local function ArmorAlert(text, color)
    if db.raidAlerts then
        ns.RaidAlert(text, color, nil, "bell")
    end
end

local function Wanted(kind)
    if kind == "stone" then
        return db.buffStone
    elseif kind == "oil" then
        return db.buffOil
    elseif kind == "armor" then
        return db.buffArmor
    end

    return db.buffHealth
end

local function Tracked(kind)
    return kind == "armor" and armor or weapon[kind]
end

local function Left(kind)
    local tracked = Tracked(kind)
    return tracked and tracked.on and tracked.ends and tracked.ends - GetTime() or nil
end

local function Name(kind)
    if kind == "stone" then
        local entry = STONE_BY_ENCHANT[weapon.stone.enchant]
        return entry and entry.name or "weapon stone"
    elseif kind == "oil" then
        return "weapon oil"
    end

    return armor.name or "Demon Armor"
end

local function Missing()
    local list = {}

    if Dead() then
        return list
    end

    local function short(kind)
        local left = Left(kind)
        return left and left <= LOW
    end

    list.stone = db.buffStone and weapon.known and (not weapon.stone.on or short("stone")) and StoneChoice() ~= nil
    list.oil = db.buffOil and weapon.known and (not weapon.oil.on or short("oil")) and OilChoice() ~= nil
    list.armor = db.buffArmor and KnownArmor() ~= nil and (armor.on == false or (armor.on and short("armor")))
    list.health = db.buffHealth and KnownHealth() ~= nil and not bags.health
    return list
end

-- "Ran out" only needs saying when no icon will come up for it: the icons are off, there's
-- nothing to click, or it's a fight and it didn't get a spot on the bar.
local function Unseen(kind)
    if not db.buffIcons or not Missing()[kind] then
        return true
    end

    return InCombatLockdown() and not (group and group.spots and group.spots[kind])
end

-- Putting on oil is casting its spell, by hand or with the icon. A weapon swap or a /reload casts
-- nothing. After a cast, look each time the bags update, and once a second, for a few seconds: the
-- game can be slow to take the used-up bottle away.
local watching

local function NoneLeft(oil)
    local level = UnitLevel("player")

    if not Readable(level) then
        return false
    end

    for _, each in ipairs(OILS) do
        if each.kind == oil.kind and level >= each.level then
            local count = ns.Ask(C_Item.GetItemCount, each.item, false, true)

            if not Readable(count) or count > 0 then
                return false
            end
        end
    end

    return true
end

local function Watch()
    if not watching then
        return
    end

    if not db.buffOil or GetTime() > watching.ends then
        watching = nil
    elseif NoneLeft(watching.oil) then
        local oil = watching.oil
        watching = nil
        Notice("That was your last charge of " .. oil.name .. ". You'll need more soon", PEACH_TEXT)
    end
end

-- A stone or oil out of sight with time still left (a weapon swap) didn't run out, so
-- "ran out" only comes when its time was really up.
local function Follow(kind, seen, readable)
    local tracked = weapon[kind]
    local now = GetTime()

    if seen then
        tracked.on, tracked.ends, tracked.enchant = true, now + seen.left, seen.enchant

        if kind == "stone" then
            db.buffLastStone = STONE_BY_ENCHANT[seen.enchant].kind
        else
            db.buffLastOil = seen.enchant
        end

        if seen.left > SOON + 2 then
            tracked.warned = false
        end
    elseif readable or (tracked.on and tracked.ends and tracked.ends <= now) then
        if tracked.on then
            local due = tracked.ends and now >= tracked.ends - 3
            tracked.on, tracked.ends = false, nil

            if due and Wanted(kind) and Unseen(kind) then
                if kind == "oil" and OilChoice() == nil then
                    Notice("Your weapon oil ran out, and you don't have any more", MAGENTA_TEXT)
                else
                    Line("Your " .. Name(kind) .. " ran out")
                end
            end
        end
    end
end

local function ArmorOff(entry)
    armor.on, armor.ends = false, nil

    if db.buffArmor then
        local name = entry and entry.name or "Demon Armor"
        armor.toldAt = GetTime()
        ArmorAlert(name .. " is gone", MAGENTA)

        if Unseen("armor") then
            Line("You don't have " .. name .. " on")
        end
    end
end

-- Out of a fight the buff itself says. In a fight buffs are locked, so the clock from your
-- own cast takes over.
local function FollowArmor()
    local known = KnownArmor()

    if not known or Dead() then
        return
    end

    local now = GetTime()
    local state, entry, expires = ReadArmor()

    if state == "on" then
        armor.on, armor.name, armor.spell = true, entry.name, entry.spell

        if expires and expires > now and expires <= now + ARMOR_TIME + 5 then
            armor.ends = expires
        elseif not armor.ends or armor.ends <= now then
            armor.ends = now + ARMOR_TIME
        end

        if armor.ends - now > SOON + 2 then
            armor.warned, armor.alerted = false, false
        end
    elseif state == "off" then
        if armor.on ~= false and now >= settleUntil then
            if armor.on then
                ArmorOff(ARMOR_BY_SPELL[armor.spell] or known)
            else
                armor.on = false
            end
        end
    elseif armor.on and armor.ends and armor.ends <= now then
        ArmorOff(ARMOR_BY_SPELL[armor.spell] or known)
    end
end

-- At 5 minutes, one line names everything with 8 minutes or less, so things put on together
-- don't each get their own: "Weapon oil and Demon Armor run out in 5 minutes."
local function WarnLow()
    local armorLeft = Left("armor")

    if armorLeft and armorLeft <= LOW and not armor.alerted and db.buffArmor then
        armor.alerted = true
        ArmorAlert(Name("armor") .. ": " .. ns.Words(armorLeft) .. " left", lite.colors.title)
    end

    local due

    for _, kind in ipairs(TIMED) do
        local left = Left(kind)

        if left and left <= LOW and not Tracked(kind).warned and Wanted(kind) then
            due = math.min(due or left, left)
        end
    end

    if not due then
        return
    end

    local names, oil = {}, false

    for _, kind in ipairs(TIMED) do
        local left, tracked = Left(kind), Tracked(kind)

        if left and left <= SOON and not tracked.warned and Wanted(kind) then
            tracked.warned = true
            names[#names + 1] = Name(kind)
            oil = oil or kind == "oil"
        end
    end

    -- With no oil left to put on, the line says so, so there's time to get more.
    local soon = " in " .. ns.Words(due)
    local empty = oil and OilChoice() == nil

    if #names == 1 then
        Line("Your " .. names[1] .. " runs out" .. soon .. (empty and ", and you don't have any more" or ""))
    else
        local list = table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
        Line(list:sub(1, 1):upper() .. list:sub(2) .. " run out" .. soon .. (empty and ", and you don't have any more oil" or ""))
    end
end

local function InDungeon()
    local inside, kind = IsInInstance()
    return ns.Bool(inside) == true and (kind == "party" or kind == "raid")
end

-- Once per visit to a dungeon or raid, after the loading screen settles, one line for
-- whatever's missing: "Missing: Spellstone, weapon oil, Demon Armor, Healthstone."
local function DungeonCheck()
    checkAt = nil
    local stone, oil, readable = ReadWeapon()
    local names = {}

    if readable then
        local kind = StoneChoice()

        if db.buffStone and not stone and kind then
            names[#names + 1] = kind == "fire" and "Firestone" or "Spellstone"
        end

        if db.buffOil and not oil then
            names[#names + 1] = "weapon oil"
        end
    end

    local known = KnownArmor()

    if db.buffArmor and known and not Dead() and not (armor.toldAt and GetTime() - armor.toldAt < TOLD_TIME) then
        local state = ReadArmor()

        if state == "off" or (state == nil and not armor.on) then
            names[#names + 1] = known.name
        end
    end

    if db.buffHealth and KnownHealth() and not bags.health then
        names[#names + 1] = "Healthstone"
    end

    if #names > 0 then
        Line("Missing: " .. table.concat(names, ", "))
    end
end

-- The icons
local function ItemIcon(id)
    if C_Item and C_Item.GetItemIconByID then
        return C_Item.GetItemIconByID(id)
    end

    return GetItemIcon and GetItemIcon(id)
end

local function SpellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then
        return C_Spell.GetSpellTexture(id)
    end

    return GetSpellTexture and GetSpellTexture(id)
end

local function ItemName(id, fallback)
    local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
    return Readable(name) and name or fallback
end

local function SpellName(id, fallback)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    return Readable(name) and name or fallback
end

-- What each icon shows and does right now.
local function Plan(kind)
    if kind == "stone" then
        local _, inBags, known = StoneChoice()
        local entry = inBags and inBags.entry or known or STONES[1]
        local plan = { icon = ItemIcon(entry.item), name = ItemName(entry.item, entry.name), gray = not inBags }

        if inBags then
            plan.step, plan.item = "give", inBags.bag .. " " .. inBags.slot
        elseif known then
            plan.step, plan.item = "make", "item:" .. known.item
        end

        plan.spell = known and known.create
        return plan
    elseif kind == "oil" then
        local oil = OilChoice() or OILS[1]
        local where = bags.oils[oil.item]
        return { icon = ItemIcon(oil.item), name = ItemName(oil.item, oil.name),
            item = where and (where.bag .. " " .. where.slot), tip = where and "Click to put it on your weapon" }
    elseif kind == "health" then
        local spell = KnownHealth()
        return { icon = SpellIcon(spell or HEALTH_SPELLS[#HEALTH_SPELLS]), name = "Healthstone",
            spell = spell, tip = spell and "Click to make one" }
    end

    local entry = KnownArmor() or ARMORS[6]
    return { icon = SpellIcon(entry.spell), name = SpellName(entry.spell, entry.name),
        spell = KnownArmor() and entry.spell, tip = KnownArmor() and "Click to cast it" }
end

local function Shade(button, gray)
    button.art:SetDesaturated(gray == true)
    local shade = gray and 0.6 or 1
    button.art:SetVertexColor(shade, shade, shade)
end

-- Out of a fight only. The stone's step and sticky are for its click in a fight.
local function Arm(button, plan)
    ns.SecureClicks(button)

    for _, name in ipairs({ "type", "item", "spell", "target-slot", "step", "sticky" }) do
        button:SetAttribute(name, nil)
    end

    button.step = nil

    if adjusting then
        plan.tip = "Adjusting the icon bar. Clicks do nothing."
    elseif plan.step then
        button.step = plan.step
        button:SetAttribute("step", plan.step)
        button:SetAttribute("sticky", plan.step == "give")
        button:SetAttribute("type", plan.step == "give" and "item" or "spell")
        button:SetAttribute("item", plan.item)
        button:SetAttribute("spell", plan.spell)
        button:SetAttribute("target-slot", WEAPON_SLOT)
    elseif plan.item then
        button:SetAttribute("type", "item")
        button:SetAttribute("item", plan.item)
        button:SetAttribute("target-slot", WEAPON_SLOT)
    elseif plan.spell then
        button:SetAttribute("type", "spell")
        button:SetAttribute("spell", plan.spell)
    end

    button.plan = plan
    button.art:SetTexture(plan.icon)
    Shade(button, plan.gray)
end

local function Signature(missing)
    local parts = { db.buffIcons and "on" or "off", db.buffSize, adjusting and "adjust" or "", db.buffX, db.buffY,
        KnownHealth() or "-" }

    for _, kind in ipairs(ORDER) do
        parts[#parts + 1] = (adjusting or missing[kind]) and kind or "-"
    end

    local stoneKind, inBags, known = StoneChoice()
    local oil = OilChoice()
    local where = oil and bags.oils[oil.item]
    local armorEntry = KnownArmor()
    parts[#parts + 1] = tostring(stoneKind) .. (inBags and (inBags.bag .. ":" .. inBags.slot .. ":" .. inBags.entry.item) or "")
        .. (known and known.create or "")
    parts[#parts + 1] = oil and (oil.item .. ":" .. where.bag .. ":" .. where.slot) or "-"
    parts[#parts + 1] = armorEntry and armorEntry.spell or "-"
    return table.concat(parts, "|")
end

local function Gap(size)
    return math.max(2, math.floor(size * 0.08 + 0.5))
end

local function Place(button, index, size, gap)
    button:SetSize(size, size)
    button.glow:SetSize(size * 2, size * 2)
    button.timer:SetFont(TIMER_FONT, math.max(9, math.floor(size * 0.36 + 0.5)), "OUTLINE")
    button:ClearAllPoints()
    button:SetPoint("LEFT", group, "LEFT", (index - 1) * (size + gap), 0)
end

-- In a fight the buttons can't be shown, hidden or moved, so the ones with a spot fade in when
-- they're needed and out when they're not. A faded one's cover eats the click.
local function Fade(missing)
    local spots = group.spots

    if not spots then
        return
    end

    for kind in pairs(spots) do
        local button, need = buttons[kind], missing[kind] and true or false
        button:SetAlpha(need and 1 or 0)
        button.cover:SetShown(not need)
        button.glow:SetShown(need)
    end

    if spots.stone then
        local _, inBags = StoneChoice()
        Shade(buttons.stone, not inBags)
    end
end

-- What's on screen is checked against what should be every time, so a bar that got out of step
-- can't stay that way.
local function InStep(list)
    local want = {}

    for _, kind in ipairs(list) do
        want[kind] = true
    end

    for kind, button in pairs(buttons) do
        if button:IsShown() ~= (want[kind] == true) then
            return false
        elseif want[kind] and (button:GetAlpha() < 1 or button.cover:IsShown()) then
            return false
        elseif button.glow:IsShown() ~= (want[kind] == true) then
            return false
        end
    end

    local stone = buttons.stone

    if want.stone and stone:GetAttribute("step") ~= stone.step then
        return false
    end

    return group:IsShown() == (#list > 0)
end

local function Layout(force)
    if not group then
        return
    end

    local missing = Missing()

    if InCombatLockdown() then
        Fade(missing)
        return
    end

    local list = {}

    for _, kind in ipairs(ORDER) do
        if adjusting or (db.buffIcons and missing[kind]) then
            list[#list + 1] = kind
        end
    end

    local signature = Signature(missing)

    if not force and signature == group.signature and InStep(list) then
        return
    end

    group.signature, group.spots = nil, nil
    local size = db.buffSize
    local gap = Gap(size)
    local wanted = {}

    for i, kind in ipairs(list) do
        local button = buttons[kind]
        wanted[kind] = true
        Arm(button, Plan(kind))
        Place(button, i, size, gap)
        button:SetAlpha(1)
        button.cover:Hide()
        button.glow:Show()
        button:Show()
    end

    for kind, button in pairs(buttons) do
        if not wanted[kind] then
            button:Hide()
            button:SetAlpha(1)
            button.cover:Hide()
            button.glow:Hide()
        end
    end

    group:SetSize(math.max(1, #list * size + (#list - 1) * gap), size)
    group:ClearAllPoints()
    group:SetPoint("CENTER", UIParent, "CENTER", db.buffX, db.buffY)
    group:SetShown(#list > 0)
    group.signature = signature
end

-- Right as a fight starts, before the lock: every icon that's switched on and has something to
-- click gets a spot. What's needed stays bright where it is, and the rest wait after it, faded
-- out under their covers.
local function Fight()
    if not group or InCombatLockdown() then
        return
    end

    local missing = Missing()
    local list = {}

    for pass = 1, 2 do
        for _, kind in ipairs(ORDER) do
            local need = missing[kind] and true or false

            if db.buffIcons and Wanted(kind) and need == (pass == 1) then
                local plan = Plan(kind)

                if plan.step or plan.item or plan.spell then
                    list[#list + 1] = { kind = kind, plan = plan, need = need }
                end
            end
        end
    end

    local size = db.buffSize
    local gap = Gap(size)
    local spots, up = {}, 0

    for _, button in pairs(buttons) do
        up = up + (button:IsShown() and 1 or 0)
    end

    if up == 0 then
        group:SetSize(size, size)
    end

    for i, spot in ipairs(list) do
        local button = buttons[spot.kind]
        spots[spot.kind] = true
        Arm(button, spot.plan)
        Place(button, i, size, gap)
        button:SetAlpha(spot.need and 1 or 0)
        button.cover:SetShown(not spot.need)
        button.glow:SetShown(spot.need)
        button:Show()
    end

    for kind, button in pairs(buttons) do
        if not spots[kind] then
            button:Hide()
            button.glow:Hide()
        end
    end

    group.spots, group.signature = spots, nil
    group:SetShown(#list > 0)
end

local function Short(seconds)
    if seconds > 60 then
        return math.ceil(seconds / 60) .. "m"
    end

    return math.max(1, math.ceil(seconds)) .. "s"
end

local function Timers()
    for kind, button in pairs(buttons) do
        local left = not adjusting and Left(kind)
        button.timer:SetText(left and left <= LOW and Short(left) or "")
    end
end

local function SetSize(value)
    local size = tonumber(value)

    if size then
        db.buffSize = math.max(24, math.min(64, math.floor(size / 4 + 0.5) * 4))
        Layout()
    end
end

local function Tooltip(button)
    local plan = button.plan

    if not plan then
        return
    end

    local muted = lite.colors.muted
    local tip = plan.tip

    if button.kind == "stone" and not adjusting then
        local step = button:GetAttribute("step")
        tip = step == "give" and "Click to put it on your weapon" or step == "make" and "Click to make one" or nil
    end

    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:AddLine(plan.name)

    if tip then
        GameTooltip:AddLine(tip, muted[1], muted[2], muted[3])
    end

    if not InCombatLockdown() then
        GameTooltip:AddLine("Shift-drag to move, Shift-scroll to resize", muted[1], muted[2], muted[3])
    end

    GameTooltip:Show()
end

local function WatchWheel(button)
    if not InCombatLockdown() then
        button:EnableMouseWheel(IsShiftKeyDown() and button:IsMouseOver() and true or false)
    end
end

-- Each icon has the game's own art, a thin violet edge, and a soft violet glow around it that
-- breathes once every 2.4 seconds, all with corners curved a tenth of the icon's width. The edge
-- is a violet rounded square behind the art; the art, rounded the same way, sits one screen pixel
-- inside it, so the line stays thin and follows the curve at any size. The glows sit on a plain
-- layer under all the icons, so one icon's glow never tints the icon next to it, and each shows
-- and hides with its icon.
local function Edge(button)
    local pixel = lite.Pixel(button)
    button.back = button:CreateTexture(nil, "BORDER")
    button.back:SetAllPoints()
    button.back:SetTexture(ROUND)
    button.back:SetVertexColor(VIOLET[1], VIOLET[2], VIOLET[3])
    button.art:ClearAllPoints()
    button.art:SetPoint("TOPLEFT", pixel, -pixel)
    button.art:SetPoint("BOTTOMRIGHT", -pixel, pixel)
    button.mask = button:CreateMaskTexture()
    button.mask:SetAllPoints(button.art)
    button.mask:SetTexture(ROUND, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    button.art:AddMaskTexture(button.mask)
end

local function BuildButton(kind)
    local button = CreateFrame("Button", "MaliShardsBuff" .. kind:sub(1, 1):upper() .. kind:sub(2), group,
        "SecureActionButtonTemplate")
    button.kind = kind
    button:SetFrameLevel(group:GetFrameLevel() + 2)
    button:SetAttribute("shift-type1", "none")
    button:RegisterForDrag("LeftButton")
    button.glow = group.halo:CreateTexture(nil, "BACKGROUND")
    button.glow:SetPoint("CENTER", button, "CENTER")
    button.glow:SetTexture(GLOW)
    button.glow:SetBlendMode("ADD")
    button.glow:SetVertexColor(VIOLET[1], VIOLET[2], VIOLET[3])
    button.glow:Hide()
    button.art = button:CreateTexture(nil, "ARTWORK")
    button.art:SetAllPoints()
    button.art:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    Edge(button)
    button.timer = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    button.timer:SetPoint("BOTTOMRIGHT", -2, 3)
    button.timer:SetTextColor(1, 1, 1)
    button.timer:SetFont(TIMER_FONT, 13, "OUTLINE")
    button.timer:SetShadowOffset(0, 0)

    local pulse = button.glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.45)
    fade:SetDuration(1.2)
    fade:SetSmoothing("IN_OUT")
    button:SetScript("OnShow", function() pulse:Play() end)
    button:SetScript("OnHide", function() pulse:Stop() end)

    button.cover = CreateFrame("Frame", nil, button)
    button.cover:SetAllPoints(button)
    button.cover:EnableMouse(true)
    button.cover:Hide()

    button:SetScript("OnDragStart", function()
        if IsShiftKeyDown() and not InCombatLockdown() then
            GameTooltip:Hide()
            group:StartMoving()
        end
    end)
    button:SetScript("OnDragStop", function()
        group:StopMovingOrSizing()
        local x, y = group:GetCenter()
        local parentX, parentY = UIParent:GetCenter()
        db.buffX = math.floor(x - parentX + 0.5)
        db.buffY = math.floor(y - parentY + 0.5)
        Layout(true)
    end)
    button:SetScript("OnMouseWheel", function(_, delta)
        if IsShiftKeyDown() and not InCombatLockdown() then
            SetSize(db.buffSize + (delta > 0 and 4 or -4))
        end
    end)
    button:SetScript("OnEvent", WatchWheel)
    button:SetScript("OnEnter", function(self)
        self:RegisterEvent("MODIFIER_STATE_CHANGED")
        WatchWheel(self)
        tipToken = tipToken + 1
        local token = tipToken
        C_Timer.After(0.5, function()
            if token == tipToken and self:IsMouseOver() then
                Tooltip(self)
            end
        end)
    end)
    button:SetScript("OnLeave", function(self)
        self:UnregisterEvent("MODIFIER_STATE_CHANGED")

        if not InCombatLockdown() then
            self:EnableMouseWheel(false)
        end

        tipToken = tipToken + 1
        GameTooltip:Hide()
    end)
    button:Hide()
    return button
end

local function BuildIcons()
    group = CreateFrame("Frame", "MaliShardsBuffs", UIParent)
    group:SetFrameStrata("MEDIUM")
    group:SetMovable(true)
    group:SetClampedToScreen(true)
    group:Hide()
    group.halo = CreateFrame("Frame", nil, group)
    group.halo:SetAllPoints(group)
    group.halo:SetFrameLevel(group:GetFrameLevel() + 1)

    for _, kind in ipairs(ORDER) do
        buttons[kind] = BuildButton(kind)
    end

    local header = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    SecureHandlerWrapScript(buttons.stone, "OnClick", header, STONE_PRE, STONE_POST)
end

-- Adjust icon bar: while it's lit, every icon stays up so you can move and size them, and
-- clicks do nothing. It goes dark when you leave the tab, a fight starts, or you reload.
local function SetAdjusting(on)
    if on and not group then
        ns.Message("The icons are only for warlocks.")
        on = false
    elseif on and InCombatLockdown() then
        ns.Message("The icons can't be adjusted in a fight. Try again once it ends.")
        on = false
    end

    adjusting = on and true or false

    if controls.adjust then
        controls.adjust:SetLit(adjusting)
    end

    Layout(true)
    Timers()
end

local function Reset()
    db.buffX, db.buffY = DEFAULT_X, DEFAULT_Y
    Layout(true)
end

local function Tick()
    local stone, oil, readable = ReadWeapon()
    weapon.readable = readable
    weapon.known = weapon.known or readable
    Follow("stone", stone, readable)
    Follow("oil", oil, readable)
    FollowArmor()
    WarnLow()
    Watch()

    if checkAt and GetTime() >= checkAt then
        DungeonCheck()
    end

    Layout()
    Timers()
end

-- Options: the Buffs tab
function buffs.Options(pages)
    local page = pages.buffs
    lite.Section(page, "Reminders", -40)
    controls.stone = lite.Switch(page, "Weapon stone reminder", -56, function(on)
        db.buffStone = on
        Layout()
    end, "Starts with Spellstone, then follows whichever stone you put on last.")
    controls.oil = lite.Switch(page, "Weapon oil reminder", -80, function(on)
        db.buffOil = on
        Layout()
    end, "Starts with the best oil in your bags, wizard oil first, then follows whichever kind you put on last.")
    controls.armor = lite.Switch(page, "Demon Armor reminder", -104, function(on)
        db.buffArmor = on
        Layout()
    end)
    controls.health = lite.Switch(page, "Healthstone reminder", -128, function(on)
        db.buffHealth = on
        Layout()
    end)

    lite.Section(page, "Icons", -162)
    controls.icons = lite.Switch(page, "Show icons when something's low", -178, function(on)
        db.buffIcons = on
        Layout()
    end)
    local hint = lite.Text(page, 11, lite.colors.muted)
    hint:SetPoint("TOPLEFT", 14, -206)
    hint:SetText("Shift-drag moves it. Shift-scroll resizes it.")
    controls.adjust = lite.Button(page, "Adjust icon bar", ns.layout.half, 14, -234, function()
        SetAdjusting(not adjusting)
    end)
    lite.Button(page, "Reset position", ns.layout.half, ns.layout.right, -234, Reset)

    page:HookScript("OnShow", function()
        controls.stone:SetOn(db.buffStone)
        controls.oil:SetOn(db.buffOil)
        controls.armor:SetOn(db.buffArmor)
        controls.health:SetOn(db.buffHealth)
        controls.icons:SetOn(db.buffIcons)
    end)
    page:HookScript("OnHide", function()
        if adjusting then
            SetAdjusting(false)
        end
    end)
end

-- Events
local events = CreateFrame("Frame")

function buffs.Load(saved)
    db = saved
    db.buffStone = db.buffStone ~= false
    db.buffOil = db.buffOil == true
    db.buffArmor = db.buffArmor ~= false
    db.buffIcons = db.buffIcons ~= false
    db.buffHealth = db.buffHealth == true

    if db.buffLastStone ~= "fire" then
        db.buffLastStone = "spell"
    end

    if type(db.buffSize) ~= "number" or db.buffSize < 24 or db.buffSize > 64 then
        db.buffSize = 36
    end

    if type(db.buffX) ~= "number" or type(db.buffY) ~= "number" then
        db.buffX, db.buffY = DEFAULT_X, DEFAULT_Y
    end
end

function buffs.Login()
    if not IsWarlock() then
        return
    end

    BuildIcons()
    ScanBags()

    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED",
        "PLAYER_REGEN_ENABLED", "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
        "SPELLS_CHANGED", "CVAR_UPDATE", "WEAPON_ENCHANT_CHANGED" }) do
        events:RegisterEvent(event)
    end

    ticker = CreateFrame("Frame")
    ticker.elapsed = 0
    ticker:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = self.elapsed + elapsed

        if self.elapsed >= 1 then
            self.elapsed = 0
            Tick()
        end
    end)
end

events:SetScript("OnEvent", function(self, event, unit, ...)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        local _, spellID = ...

        if unit == "player" and Readable(spellID) and OIL_BY_SPELL[spellID] then
            watching = { oil = OIL_BY_SPELL[spellID], ends = GetTime() + WATCH }
        elseif unit == "player" and Readable(spellID) and ARMOR_BY_SPELL[spellID] then
            local entry = ARMOR_BY_SPELL[spellID]
            armor.on, armor.name, armor.spell = true, entry.name, spellID
            armor.ends, armor.warned, armor.alerted = GetTime() + ARMOR_TIME, false, false
            Layout()
        end
    elseif event == "PLAYER_DEAD" then
        armor.died = armor.on == true
        armor.on, armor.ends = false, nil
        Layout()
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        -- Armor always falls off at death. Your return is a plain event, readable in a fight.
        if armor.died and ns.Bool(ns.Ask(UnitIsGhost, "player")) ~= true then
            armor.died = false
            ArmorOff(ARMOR_BY_SPELL[armor.spell] or KnownArmor())
            Layout()
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        settleUntil = GetTime() + SETTLE_TIME
        ScanBags()

        if InDungeon() then
            local id = select(8, GetInstanceInfo())

            if id ~= visit then
                visit, checkAt = id, GetTime() + SETTLE_TIME
            end
        else
            visit, checkAt = nil, nil
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if adjusting then
            adjusting = false

            if controls.adjust then
                controls.adjust:SetLit(false)
            end
        end

        Fight()
    elseif event == "PLAYER_REGEN_ENABLED" then
        Layout(true)
    elseif event == "BAG_UPDATE_DELAYED" then
        ScanBags()
        Layout()
        Watch()
    elseif event == "WEAPON_ENCHANT_CHANGED" then
        Tick()
    else
        Layout(true)
    end
end)
