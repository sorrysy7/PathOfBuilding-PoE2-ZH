-- Read the squire's own main-hand hit. The player's ModDB, passives and
-- socket unlocks do not belong to this actor. Never change an inventory item.
local Gear = {}
local slots = {"Weapon 1", "Weapon 2", "Helmet", "Body Armour", "Gloves", "Boots"}
local damage = {Physical="phys", Fire="fire", Cold="cold", Lightning="light", Chaos="chaos"}
local fields = {
    BASE = {Str="str", Dex="dex", Int="int", Accuracy="accuracy", CritChance="critBase", CritMultiplier="critBonusBase",
        DamageGainAsRandom="gain", PhysicalDamageGainAsRandom="gainPhysAsRandom", MaximumRage="maxRageBonus"},
    INC = {Damage="inc", ElementalDamage="ele", Speed="speed", Str="strInc", Dex="dexInc", Int="intInc", Accuracy="accuracyInc",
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
local attributes = {Str="str", Dex="dex", Int="int"}
local function applies(mod, conditions, index)
    local scale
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
        elseif tag.type == "PerStat" and attributes[tag.stat] then
            -- Defer complete attribute steps to the damage calculation. Never
            -- treat an unsupported cap, actor or compound step as a flat mod.
            if scale or tag.actor or tag.statList or tag.limit or tag.limitVar or tag.base
                    or tag.divVar or (tonumber(tag.div or 1) or 0) <= 0 then return false end
            scale = tag
        else
            return false
        end
    end
    return true, scale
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
local hitKinds={Hit=true,["Melee Hit"]=true,["Attack Hit"]=true,["Melee Weapon Hit"]=true}
local function rageOnHit(text,line)
    if not text:find(" Rage on ",1,true) then return end
    if line.range and text:find("%(%d+%-%d+%)") then
        text=itemLib.applyRange(text,line.range,line.valueScalar,line.corruptedRange)
    end
    -- Corrupted weapon implicits say "Grants 1 Rage on Hit". Reject
    -- conditional suffixes even if ModParser exposes CanGainRage for them.
    local verb,n,kind=text:match("^(%a+) (%d+) Rage on (.+)$")
    if (verb=="Gain" or verb=="Grants") and hitKinds[kind] then return tonumber(n) end
end
local function combatEffects(out, item)
    for _, kind in ipairs(lineKinds) do
        for _, line in ipairs(item[kind] or {}) do
            local text = line.line or ""
            if not line.disabled and not line.bonded then
                local seconds, tail = text:match("^Gain Finality for ([%d.]+) seconds per Combo expended when using Skills(.*)$")
                -- The two unparsed Duality lines sometimes share one entry.
                if seconds and tail ~= "" and not tail:match("^%s+Gain [^%a]+ Guard for [%d.]+ seconds per Combo expended when using Skills$") then
                    seconds = nil
                end
                local rage = rageOnHit(text,line)
                if (seconds or rage) and item:CheckModLineVariant(line) then
                    out.finalityPerCombo = math.max(out.finalityPerCombo, tonumber(seconds) or 0)
                    out.rageOnHit = math.max(out.rageOnHit, tonumber(rage) or 0)
                end
            end
        end
    end
end

-- Count only actual Runes in the Squire's equipment. Empty sockets, Soul
-- Cores, Idols and unidentified augments do not grant this multiplier.
local function runeEffects(out, item)
    if not item.runes or (item.itemSocketCount or 0) == 0 then return end
    local broad, specific = item:GetSocketedAugmentTypes()
    for i = 1, item.itemSocketCount do
        local rune = data.itemMods.Runes[item.runes[i]]
        local entry = rune and (rune[specific] or rune[broad])
        if entry and entry.type == "Rune" then out.runes = out.runes + 1 end
    end
    -- 0.28 exports this modifier on two lines. Only handle the unparsed
    -- version, so a complete native modifier cannot become a second gain.
    local lines = item.runeModLines or {}
    for i, line in ipairs(lines) do
        if line.extra and not line.disabled and not line.bonded and item:CheckModLineVariant(line) then
            local text, tail = line.line or "", lines[i+1]
            if tail and not tail.disabled and not tail.bonded and tail.line == "Rune Socketed in Equipped Items"
                    and item:CheckModLineVariant(tail) then text = text.." "..tail.line end
            local gain = text:match("^Gain (%d+)%% of Damage as Extra Damage of a random Element per Rune Socketed in Equipped Items$")
            if gain then out.runeGain = out.runeGain + tonumber(gain) * (line.displayValueScalar or 1) end
        end
    end
end

local function addStep(out, scale, key, value)
    local stat, div = attributes[scale.stat], tonumber(scale.div or 1)
    -- Minimum and maximum damage arrive as separate mods. Store one
    -- average per step without rounding the average hit.
    for _, row in ipairs(out.perStat) do
        if row.stat == stat and row.div == div and row.key == key then
            row.value = row.value + value
            return
        end
    end
    table.insert(out.perStat, {stat=stat, div=div, key=key, value=value})
end

local function add(out, mod, scale, overrides)
    local name, v = mod.name, mod.value
    local field = fields[mod.type] and fields[mod.type][name]
    local flat = mod.type == "BASE" and damage[name:match("^(%a+)Min$") or name:match("^(%a+)Max$")]
    if scale then
        if type(v) == "number" and (field == "inc" or field == "speed" or flat) then
            addStep(out, scale, field or flat, flat and v / 2 or v)
        end
    elseif field and type(v) == "number" then
        out[field] = out[field] + v
    elseif name == "EnemyModifier" and mod.type == "LIST" then
        local enemy = v.mod
        local tag = enemy and enemy[1]
        if enemy and enemy.type == "OVERRIDE" and enemy.value == 0 and not enemy[2]
                and tag and tag.type == "ActorCondition" and tag.actor == "enemy"
                and tag.var == "EnemyInPresence" and not tag.neg then
            overrides[enemy.name] = true
        end
    elseif name == "GemProperty" and mod.type == "LIST" and v.key == "level" then
        local attack = gemMatches(data.gems["Metadata/Items/Gems/SkillGemWhirlingAssault"], v)
        local bell = gemMatches(data.gems["Metadata/Items/Gems/SkillGemTempestBell"], v)
        local key = attack and bell and "melee" or attack and "strike" or bell and "bellLevel"
        if key then out[key] = out[key] + v.value end
    elseif name == "SpellDamageAppliesToAttacks" and mod.type == "FLAG" and v then
        out.crown = true
    elseif name == "CritMultiplier" and mod.type == "OVERRIDE" and v == 250 then
        out.maligaro = true
    elseif flat and type(v) == "number" then
        out[flat] = out[flat] + v / 2
    end
end

function Gear.isShield(item)
    return item and item.base and item.base.tags and item.base.tags.shield
end

-- Use the same slot rules during import, item previews and calculations.
-- A Knight's Giant's Blood cannot grant extra weapon slots to the Squire.
function Gear.weaponType(kind)
    local info=data.weaponTypeInfo[kind]
    return info and info.melee and kind~="Talisman" and kind~="None" and kind~="Fishing Rod"
end

function Gear.mainHand(item)
    return item and item.base and Gear.weaponType(item.type) and item.weaponData and item.weaponData[1]~=nil
end

function Gear.offHand(item,main)
    if not (item and item.base) or item==main then return false end
    if main and not (main.base and main.base.tags and main.base.tags.onehand) then return false end
    -- ItemsTab:IsItemValidForSlot treats spears as main hand only.
    return Gear.isShield(item) or item.type=="Focus" or (Gear.mainHand(item) and item.type~="Spear"
        and data.weaponTypeInfo[item.type].oneHand and item.base.tags and item.base.tags.one_hand_weapon)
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
        finalityPerCombo=0, rageOnHit=0, perStat={}, runes=0, runeGain=0, noEleRes=false,
    }
    if off and not Gear.offHand(off,first) then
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
            runeEffects(out, item)
            local overrides = {}
            local mods = item.modList or (item.slotModList and item.slotModList[index]) or {}
            for _, mod in ipairs(mods) do
                local f, kw = mod.flags or 0, mod.keywordFlags or 0
                local appliesHere, scale = applies(mod, conditions, index)
                if appliesHere then
                    if AND64(flags, f) == f and MatchKeywordFlags(keywords, kw) then
                        add(out, mod, scale, overrides)
                    elseif not scale and mod.name == "Damage" and mod.type == "INC" and f == ModFlag.Spell and kw == 0 then
                        out.spell = out.spell + mod.value
                    end
                end
            end
            if overrides.FireResist and overrides.ColdResist and overrides.LightningResist then out.noEleRes = true end
        end
    end
    -- Extra percentage points above the normal 100% critical damage bonus.
    -- The caller applies Maligaro's override and the Iron Will / Crown synergy.
    out.critBonus = out.critBonusBase + out.critBonusInc + out.critBonusBase * out.critBonusInc / 100
    return out
end

return Gear
