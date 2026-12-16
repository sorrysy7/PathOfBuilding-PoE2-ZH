-- Run from the repository root with Lua 5.1 or LuaJIT. No PoB profile needed.
function LoadModule(name)
    assert(name=="Adapter/WeaponRules")
    return dofile("plugins/WeaponRules.lua")
end
local Engine = dofile("plugins/GearAdvisor/Engine.lua")
local function item(kind, name)
    return { type = kind, name = name, base = { type = kind } }
end
local ring, sword = item("Ring", "Ring"), item("Sword", "Sword")
local items = {
    [1] = item("Ring", "Worn"), [3] = ring, [6] = sword, [7] = item("Jewel", "Jewel"),
    [8] = item("Shield", "Shield"), [9] = item("Sword", "Other set"),
}
local slots = {
    ["Ring 1"] = { selItemId = 1, slotNum = 1 },
    ["Ring 2"] = { selItemId = 0, slotNum = 2 },
    ["Ring 3"] = { selItemId = 0, slotNum = 3, shown = function() return false end },
    ["Weapon 1"] = { selItemId = 9, weaponSet = 1 },
    ["Weapon 1 Swap"] = { selItemId = 0, weaponSet = 2, shown = function() return false end },
    ["Weapon 2 Swap"] = { selItemId = 8, weaponSet = 2 },
}
local tab = { items = items, slots = slots, activeItemSet = { weaponSet = 1 } }
function tab:IsItemValidForSlot(candidate, name, itemSet)
    if candidate.type == "Ring" then return name:match("^Ring") end
    if candidate.type == "Sword" then return name:match("^Weapon 1") end
    if candidate.type == "Shield" and name == "Weapon 2 Swap" then
        return not self.items[itemSet["Weapon 1 Swap"].selItemId].twoHanded
    end
end

local base = { CombinedDPS = 100, TotalEHP = 200, FireResist = 80, MissingFireResist = 0,
    ColdResist = 42, MissingColdResist = 33, SpiritUnreserved = -2 }
local after = { CombinedDPS = 110, TotalEHP = 230, FireResist = 80, MissingFireResist = 0,
    ColdResist = 42, MissingColdResist = 33, SpiritUnreserved = -2 }
local build = { itemsTab = tab, calcsTab = { mainEnv = { weaponSet = 2 } }, characterLevel = 60 }
local trial,weaponSet
function build.calcsTab:GetMiscCalculator()
    return function(override, full)
        assert(not full and override.repItem and slots[override.repSlotName])
        return after,trial,weaponSet
    end, base
end

local choices = Engine.candidates(build)
assert(#choices == 2 and choices[1].item == ring and choices[2].item == sword)
local rows = Engine.evaluate(build, choices[1])
assert(#rows == 2 and rows[1].slot == "Ring 1" and rows[2].slot == "Ring 2")
assert(rows[1].dps == 10 and rows[1].ehp == 15 and not rows[1].blocked)
assert(rows[1].beforeDps == 100 and rows[1].afterEhp == 230)
local hand = Engine.evaluate(build, choices[2])
assert(#hand == 1 and hand[1].slot == "Weapon 1 Swap" and not hand[1].blocked)
assert(hand[1].slotLabel:find("2组", 1, true))
-- An off-hand, trigger or fallback skill can leave a positive DPS number.
-- It must never make an ineligible main-hand weapon usable.
local function skill(id,flags)
    return {activeEffect={grantedEffect={id=id},statSet={skillFlags=flags}}}
end
local env=build.calcsTab.mainEnv
env.player={mainSkill=skill("A",{weapon1Attack=true})}
weaponSet=2
for _,s in ipairs({skill("A",{weapon2Attack=true}),skill("A",{disable=true}),skill("B",{weapon1Attack=true})}) do
    trial=s
    local row=Engine.evaluate(build,choices[2])[1]
    assert(row.skillConflict and row.hard and row.afterDps>0)
end
trial=skill("A",{weapon1Attack=true})
assert(not Engine.evaluate(build,choices[2])[1].skillConflict)
weaponSet=1
assert(Engine.evaluate(build,choices[2])[1].skillConflict)
env.player,trial,weaponSet=nil,nil,nil
sword.twoHanded = true
assert(Engine.evaluate(build, choices[2])[1].blocked)
assert(not items[-1] and slots["Weapon 2 Swap"].selItemId == 8 and tab.activeItemSet.weaponSet == 1)

-- Overcap can be spent. Losing effective resistance, losing a cap or
-- increasing an existing deficit must prevent a recommendation.
local function denied(field, value)
    local previous = after[field]
    after[field] = value
    local evaluated = Engine.evaluate(build, choices[1])
    assert(evaluated[1].blocked and Engine.rank(evaluated, "damage")[1].reason)
    after[field] = previous
end
denied("MissingFireResist", 1)
denied("FireResist", 79)
denied("ColdResist", 41)
denied("SpiritUnreserved", -3)
denied("CombinedDPS", 0)
after.Str = 100
denied("ReqStr", 101)
ring.requirements = { level = 61 }
assert(Engine.evaluate(build, choices[1])[1].blocked)
ring.requirements = nil
ring.slotModList = { [2] = { { { type = "DisablesItem", slotName = "Ring 1" } } } }
local restricted = Engine.evaluate(build, choices[1])
assert(not restricted[1].blocked and restricted[2].blocked)
assert(slots["Ring 1"].selItemId == 1 and slots["Ring 2"].selItemId == 0)

local entries = {
    { key = "a", dps = 30, ehp = -10 }, { key = "b", dps = 8, ehp = 12 },
    { key = "c", dps = 100, ehp = 50, blocked = "unavailable" },
    { key = "d", dps = 40, ehp = -45 }, { key = "e", dps = 0, ehp = 0 },
}
local prices = { a = 4, b = 2, c = 1, e = 0 }
local value = Engine.rank(entries, "value", nil, prices)
assert(value[1].key == "b" and value[1].score == 5 and value[2].score == 2.5)
for i = 3, #value do assert(value[i].reason) end
assert(Engine.rank(entries, "damage", nil, prices)[1].key == "d")
assert(Engine.rank(entries, "damage", 4, prices)[1].key == "a")
assert(Engine.rank(entries, "defence", 2, prices)[1].key == "b")
assert(Engine.rank(entries, "damage", 0, prices)[1].reason)
assert(not entries[1].price and not entries[1].reason and not entries[1].score)
assert(Engine.rank({entries[4]}, "value", nil, { d = 1 })[1].reason)
assert(Engine.rank({entries[4]}, "value", nil, { d = 0 })[1].reason)
assert(not Engine.rank({entries[4]}, "damage", 0, { d = 0 })[1].reason)
assert(not Engine.rank({entries[1]}, "damage", 0.3 - 0.1, { a = 0.2 })[1].reason)
base.CombinedDPS = 0
local zero = Engine.evaluate(build, choices[1])
assert(not zero[1].dps and Engine.rank(zero, "damage")[1].reason)
assert(not Engine.rank(zero, "defence")[1].reason)
ZhCN = { active = false }
assert(Engine.rank(entries, "value", nil, {})[1].reason == "No price")
assert(Engine.evaluate(build, choices[1])[1].slotLabel == "Ring 1")
print("PASS GearAdvisor engine")
