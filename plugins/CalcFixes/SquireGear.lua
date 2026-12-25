-- Read the squire's own main-hand hit. The player's ModDB, passives and
-- socket unlocks do not belong to this actor. Never change an inventory item.
local Gear = {}
local slots = {"Weapon 1", "Weapon 2", "Helmet", "Body Armour", "Gloves", "Boots"}
local damage = {Physical="phys", Fire="fire", Cold="cold", Lightning="light", Chaos="chaos"}
local fields = {
    BASE = {Str="str", Accuracy="accuracy", CritChance="critBase", CritMultiplier="critBonusBase",
        DamageGainAsRandom="gain", PhysicalDamageGainAsRandom="gainPhysAsRandom", MaximumRage="maxRageBonus"},
    INC = {Damage="inc", ElementalDamage="ele", Speed="speed", Str="strInc", Accuracy="accuracyInc",
        CritChance="critInc", CritMultiplier="critBonusInc"},
}
for name, key in pairs(damage) do
    fields.INC[name.."Damage"] = key.."Inc"
    fields.BASE["DamageGainAs"..name] = "gain"..key:sub(1,1):upper()..key:sub(2)
end

-- Items already equipped on the player may cache extra Bonded lines. Let
-- Item.lua select only its own Idol unlock, on a disposable slot view.
local function view(item, index)
    if item and item.GetActiveModListForSlotNum and
            item.activeBondedState ~= (item.socketedIdolsUseBondedModifiers and "idol" or nil) then
        local copy = setmetatable(copyTable(item, true), getmetatable(item))
        copy.Object, copy.weaponData, copy.armourData = copy, {}, {}
        copy:GetActiveModListForSlotNum(index, false)
        return copy
    end
    return item
end

-- A conditional buff, enemy state or character stat cannot be inferred
-- from these six items. Only accept conditions proven by the equipment and
-- the two supported melee area hits (Whirling Assault and Tempest Bell).
local function applies(mod, conditions, index)
    for _, tag in ipairs(mod) do
        if tag.neg then return false end
        if tag.type == "Condition" then
            if not conditions[tag.var] then return false end
        elseif tag.type == "SkillType" then
            local t = tag.skillType
            if t ~= SkillType.Melee and t ~= SkillType.Attack and t ~= SkillType.Hit
                    and t ~= SkillType.Area then return false end
        elseif tag.type == "InSlot" or tag.type == "SlotNumber" then
            if tag.num ~= index then return false end
        else
            return false
        end
    end
    return true
end

local function gemMatches(gem, property)
    if not gem or not (property.keyword or property.keywordList) then return false end
    for _, keyword in ipairs(property.keywordList or {property.keyword}) do
        if not calcLib.gemIsType(gem, keyword, true) then return false end
    end
    for name, min in pairs(property.gemRequirements or {}) do
        if (gem[name] or 0) <= min then return false end
    end
    return true
end

-- 0.26.0 swaps the Iron Grip / Iron Will flags in its parser. Detect the
-- active keystone itself. Never turn the two PerStat mods into flat damage.
local function ironWill(item)
    for _, line in ipairs(item.explicitModLines or {}) do
        if not line.disabled and not line.extra and line.line == "Iron Will"
                and item:CheckModLineVariant(line) then return true end
    end
    return false
end

-- 0.28 leaves Finality unparsed. CanGainRage also covers conditional sources
-- with no reliable uptime. Only explicit, active on-hit wording enables the
-- Squire's *own* stack setting. Do not infer either effect from the item name.
local lineKinds = {"explicitModLines", "implicitModLines", "runeModLines", "enchantModLines"}
local function combatEffects(out, item)
    for _, kind in ipairs(lineKinds) do
        for _, line in ipairs(item[kind] or {}) do
            local text = line.line or ""
            if not line.disabled and not line.bonded and text:find("Gain ", 1, true) == 1 then
                local seconds, tail = text:match("^Gain Finality for ([%d.]+) seconds per Combo expended when using Skills(.*)$")
                -- The two unparsed Duality lines sometimes share one entry.
                if seconds and tail ~= "" and not tail:match("^%s+Gain [^%a]+ Guard for [%d.]+ seconds per Combo expended when using Skills$") then
                    seconds = nil
                end
                if line.range and text:match("^Gain %(%d+%-%d+%) Rage on Melee Hit$") then
                    text = itemLib.applyRange(text, line.range, line.valueScalar, line.corruptedRange)
                end
                local rage = text:match("^Gain (%d+) Rage on Melee Hit$")
                if (seconds or rage) and item:CheckModLineVariant(line) then
                    out.finalityPerCombo = math.max(out.finalityPerCombo, tonumber(seconds) or 0)
                    out.rageOnHit = math.max(out.rageOnHit, tonumber(rage) or 0)
                end
            end
        end
    end
end

local function add(out, mod)
    local name, v = mod.name, mod.value
    local field = fields[mod.type] and fields[mod.type][name]
    if field and type(v) == "number" then
        out[field] = out[field] + v
    elseif name == "GemProperty" and mod.type == "LIST" and v.key == "level" then
        local attack = gemMatches(data.gems["Metadata/Items/Gems/SkillGemWhirlingAssault"], v)
        local bell = gemMatches(data.gems["Metadata/Items/Gems/SkillGemTempestBell"], v)
        local key = attack and bell and "melee" or attack and "strike" or bell and "bellLevel"
        if key then out[key] = out[key] + v.value end
    elseif name == "SpellDamageAppliesToAttacks" and mod.type == "FLAG" and v then
        out.crown = true
    elseif name == "CritMultiplier" and mod.type == "OVERRIDE" and v == 250 then
        out.maligaro = true
    elseif mod.type == "BASE" and type(v) == "number" then
        local key = damage[name:match("^(%a+)Min$") or name:match("^(%a+)Max$")]
        if key then out[key] = out[key] + v / 2 end
    end
end

function Gear.isShield(item)
    return item and item.base and item.base.tags and item.base.tags.shield
end

function Gear.read(items)
    items = items or {}
    local first = items["Weapon 1"]
    local main = first and first.weaponData and view(first, 1)
    local weapon = main and main.weaponData and main.weaponData[1] or {}
    local info = data.weaponTypeInfo[weapon.type]
    local off = items["Weapon 2"]
    local out = {
        aps=weapon.AttackRate or 0, crit=weapon.CritChance or 0, weaponType=weapon.type,
        iron=false, crown=false, maligaro=false, spell=0, melee=0, strike=0, bellLevel=0,
        finalityPerCombo=0, rageOnHit=0,
    }
    local offType = off and data.weaponTypeInfo[off.type]
    if off and (off == first or (info and not info.oneHand) or
            not (Gear.isShield(off) or off.type == "Focus" or offType and offType.oneHand)) then
        off, out.offhandIgnored = nil, true
    end
    for _, names in pairs(fields) do
        for _, key in pairs(names) do out[key] = 0 end
    end
    -- Quality, local flat rolls, local speed/crit and weapon runes are
    -- already included here. baseModList would count those a second time.
    for name, key in pairs(damage) do
        out[key] = ((weapon[name.."Min"] or 0) + (weapon[name.."Max"] or 0)) / 2
    end
    local conditions = {
        MainHandAttack=out.aps > 0, OffHandIsEmpty=not off, UsingShield=Gear.isShield(off),
        DualWielding=off and off.weaponData ~= nil, UsingMartialWeapon=out.aps > 0,
    }
    local flags = OR64(ModFlag.Attack, ModFlag.Hit, ModFlag.Melee, ModFlag.Area)
    local keywords = OR64(KeywordFlag.Attack, KeywordFlag.Hit)
    if info then
        conditions["Using"..info.flag] = true
        conditions.UsingMeleeWeapon = info.melee
        conditions[info.oneHand and "UsingOneHandedWeapon" or "UsingTwoHandedWeapon"] = true
        flags = OR64(flags, ModFlag.Weapon, ModFlag[info.flag],
            info.melee and ModFlag.WeaponMelee or ModFlag.WeaponRanged,
            info.oneHand and ModFlag.Weapon1H or ModFlag.Weapon2H)
    end
    for _, slot in ipairs(slots) do
        local index = slot == "Weapon 2" and 2 or 1
        local item = items[slot]
        if slot == "Weapon 1" then item = main end
        if slot == "Weapon 2" then item = view(off, index) end
        if item and (slot == "Weapon 1" or slot == "Weapon 2" or item.type == slot) then
            if slot == "Body Armour" then out.iron = ironWill(item) end
            combatEffects(out, item)
            local mods = item.modList or (item.slotModList and item.slotModList[index]) or {}
            for _, mod in ipairs(mods) do
                local f, kw = mod.flags or 0, mod.keywordFlags or 0
                if applies(mod, conditions, index) then
                    if AND64(flags, f) == f and MatchKeywordFlags(keywords, kw) then
                        add(out, mod)
                    elseif mod.name == "Damage" and mod.type == "INC" and f == ModFlag.Spell and kw == 0 then
                        out.spell = out.spell + mod.value
                    end
                end
            end
        end
    end
    -- Extra percentage points above the normal 100% critical damage bonus.
    -- The caller applies Maligaro's override and the Iron Will / Crown synergy.
    out.critBonus = out.critBonusBase + out.critBonusInc + out.critBonusBase * out.critBonusInc / 100
    return out
end

return Gear
