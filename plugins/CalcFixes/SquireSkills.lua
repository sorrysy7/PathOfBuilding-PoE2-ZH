-- The socketed gem is the unit of selection. Extra effects (e.g. an
-- Anvil shockwave) belong to their parent, never to a second free attack.
local Gear=LoadModule("Adapter/CalcFixes/SquireGear")
local Skills={}
local function L(zh,en) return ZhCN.active and zh or en end

-- The stock Chinese dictionary maps both Wave and Shockwave to the same
-- word. These are two independent selections in the native stat-set menu.
local partNames={Wave="主波",Shockwave="冲击波",["Forge Slam"]="锻炉落击",Impact="落地冲击"}
function Skills.partName(name)
    return ZhCN.active and (partNames[name] or ZhCN.translate(name)) or name
end

function Skills.primaryId(skill)
    local effect=skill and skill.activeEffect
    local src=effect and effect.srcInstance
    return src and (src.gemData and src.gemData.grantedEffectId or src.skillId)
        or effect and effect.grantedEffect and effect.grantedEffect.id
end

local function unsuitable(ge,gem)
    local rule=data.skills.SquireCompanionSupport
    if not rule or not ge.skillTypes or not ge.statSets or not ge.statSets[1] then
        return L("缺少原版技能或侍从规则。","Missing skill or Squire support data.")
    end
    -- Use the original skill types, before supports (or the Knight's
    -- equipment) turn the attack into a proxy skill or disable it.
    local active={skillTypes=ge.skillTypes,minionSkillTypes=ge.minionSkillTypes,
        activeEffect={grantedEffect=ge,gemData=gem.gemData}}
    if not calcLib.canGrantedEffectSupportActiveSkill(rule,active) then
        return L("不符合召唤侍从的技能限制。","Cannot be socketed in Summon Squire.")
    end
    if ge.fromItem or ge.fromTree or gem.fromItem or gem.fromTree then
        return L("物品或天赋授予的技能不能作为侍从宝石。","Not a socketable skill gem.")
    end
    if not ge.skillTypes[SkillType.Attack] then
        return L("非攻击技能，暂不计算其独立秒伤。","No standalone attack DPS for this skill.")
    end
    -- Summon Squire permits non-Talisman melee martial weapons only.
    -- A shield attack checks the shield itself instead of the main hand.
    local flags=ge.statSets[1].baseFlags or {}
    if ge.weaponTypes and not flags.shieldAttack then
        for kind,allowed in pairs(ge.weaponTypes) do
            if allowed and Gear.weaponType(kind) then return end
        end
        if ge.weaponTypes.Talisman then
            return L("此技能需要护符，侍从不能装备护符。","Requires a Talisman, which the Squire cannot equip.")
        end
        return L("此技能没有侍从可装备的近战武器。","No eligible melee weapon for this skill.")
    end
end

-- Some self-use restrictions are compound postfix expressions. Only a
-- standalone exclusion applies to every attack. Leave subexpressions
-- such as UsedByProxy AND NOT SupportedByX to CalcTools below.
local function alwaysExcludesProxy(expr)
    local operands=0
    for i=#expr,1,-1 do
        local token=expr[i]
        if token==SkillType.AND or token==SkillType.OR then
            operands=math.max(operands,1)+1
        elseif token==SkillType.NOT then
            operands=math.max(operands,1)
        elseif operands>0 then
            operands=operands-1
        elseif token==SkillType.UsedByProxy then
            return true
        end
    end
end
local function selfOnly()
    return L("该辅助不适用于侍从施放的攻击。","This support cannot modify the Squire's attack.")
end

-- Apply the proxy restriction to attacks only, never to the summon
-- itself (which can still be supported by e.g. Feeding Frenzy).
function Skills.proxyAllows(entry,skill)
    if entry.unsupported then return false,entry.unsupported end
    local support=entry.grantedEffect or data.skills[entry.id]
    local attack=skill and (skill.grantedEffect or data.skills[skill.id])
    if support and attack then
        local expr=support.excludeSkillTypes or {}
        for _,token in ipairs(expr) do
            if token==SkillType.UsedByProxy then
                local types=setmetatable({[SkillType.UsedByProxy]=true},{__index=attack.skillTypes})
                if calcLib.doesTypeExpressionMatch(expr,types) then return false,selfOnly() end
                break
            end
        end
    end
    return true
end

-- CalcSetup stores corruption separately. Do not use displayEffect here:
-- it may include the Knight's own skill levels or another preview's state.
function Skills.entry(gem,index)
    if not gem or gem.enabled==false then return end
    local def=gem.gemData
    local ge=def and def.grantedEffect or gem.grantedEffect or data.skills[gem.skillId or def and def.grantedEffectId]
    if not ge or ge.id=="SquireCompanionPlayer" or ge.id=="SquireCompanionSupport" then return end
    local entry={id=ge.id,name=def and def.name or ge.name,index=index,gem=gem,grantedEffect=ge,
        support=not not ge.support,quality=gem.quality or 0,level=math.max(1,(gem.level or 1)+(gem.corruptLevel or 0))}
    if not entry.support then entry.unsupported=unsuitable(ge,gem)
    elseif alwaysExcludesProxy(ge.excludeSkillTypes or {}) then entry.unsupported=selfOnly() end
    return entry
end

-- CalcActiveSkill's getWeaponFlags is local. Match its special weapon
-- tags here for the picker; native calculation still validates all effects.
local function matches(item,index,types,tags)
    local w=item.weaponData and (item.weaponData[index] or item.weaponData[1])
    if not w or w.cannotUseGemTag and tags and tags[w.cannotUseGemTag] then return false end
    if not types or types[w.type] then return true end
    if w.countsAsAll1H and (types.Claw or types.Dagger or types.Spear or types["One Hand Axe"]
            or types["One Hand Mace"] or types["One Hand Sword"]) then return true end
    for kind,enabled in pairs(w.asThoughUsing or {}) do
        if enabled and types[kind] then return true end
    end
    return false
end

function Skills.fits(skill,items)
    local ge=skill and (skill.grantedEffect or data.skills[skill.id])
    if not ge or ge.support then return false,L("缺少主动技能。","No active skill.") end
    if skill.unsupported then return false,skill.unsupported end
    local main,off=items and items["Weapon 1"],items and items["Weapon 2"]
    if not Gear.mainHand(main) then return false,L("请先选侍从主手武器。","Select a Squire weapon first.") end
    local flags=ge.statSets[1].baseFlags or {}
    local types=ge.skillTypes
    local info=data.weaponTypeInfo[main.type]
    if off and not Gear.offHand(off,main) then
        return false,L("主副手无法同时装备。","Incompatible main and off hand.")
    end
    if flags.shieldAttack or types[SkillType.RequiresShield] then
        if not Gear.isShield(off) then
            return false,L("此技能需要副手盾牌。","Requires a shield.")
        end
        if flags.shieldAttack then return true end
    end
    local def=skill.gem and skill.gem.gemData
    if not matches(main,1,ge.weaponTypes,def and def.tags) then
        return false,L("主手武器不符合技能限制。","Incompatible main hand.")
    end
    if types[SkillType.RequiresBothHands] and info and info.oneHand
            and not (off and ge.weaponTypes and ge.weaponTypes[off.type]) then
        return false,L("此技能还需要兼容的副手。","A compatible off hand is also required.")
    end
    if not types[SkillType.MainHandOnly] and not flags.forceMainHand then
        if off and data.weaponTypeInfo[off.type] then
            if not matches(off,2,ge.weaponTypes,def and def.tags) then
                return false,L("副手武器不符合技能限制。","Incompatible off hand.")
            end
            if types[SkillType.DualWieldRequiresDifferentTypes] and main.type==off.type then
                return false,L("需要双持两类不同武器。","Requires two different weapon types.")
            end
        elseif types[SkillType.DualWieldOnly] then
            return false,L("此技能需要双持。","Requires dual wielding.")
        end
    end
    return true
end
return Skills
