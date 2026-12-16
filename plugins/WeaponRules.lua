-- Shared by the native unique library and the advisor. Use the selected
-- skill's evaluated weapon flags, including supports and weapon exceptions.
local Rules = {}

local function text(zh,en)
    return ZhCN and ZhCN.active == false and en or zh
end

local function skillData(skill)
    local effect=skill and skill.activeEffect
    if not effect then return nil,{} end
    return effect.grantedEffect, effect.statSet and effect.statSet.skillFlags or {}
end

-- The text describes gem restrictions. The decision below uses the evaluated
-- skill, including support effects, granted skills and weapon exceptions.
function Rules.skillHint(build)
    local env=build.calcsTab.mainEnv
    local skill=env and env.player and env.player.mainSkill
    local gem,flags=skillData(skill)
    if not gem or skill.summonSkill or flags.shieldAttack then return end
    local meleeGrenade=skill.actor and skill.actor.grenadesUseMainHandMartialWeapon
        and skill.skillTypes and skill.skillTypes[SkillType.Grenade] and skill.skillTypes[SkillType.Attack]
    local allowed
    local function intersect(types)
        if not types then return end
        if not allowed then
            allowed={}
            for name,on in pairs(types) do if on then allowed[name]=true end end
        else
            for name in pairs(allowed) do if not types[name] then allowed[name]=nil end end
        end
    end
    if not meleeGrenade then intersect(gem.weaponTypes) end
    for _,effect in ipairs(skill.effectList or {}) do
        local mod=effect.grantedEffect
        if mod and mod.support then intersect(mod.weaponTypes) end
    end
    if not allowed or not next(allowed) then return end
    local function translate(name) return ZhCN and ZhCN.active and ZhCN.translate(name) or name end
    local names={}
    for name in pairs(allowed) do names[#names+1]=name end
    table.sort(names)
    for i,name in ipairs(names) do names[i]=translate(name) end
    return translate(gem.name)..text(" · 主手类型  "," · Main hand  ")..table.concat(names," / ")
end

function Rules.lostSource(build,item,slotName)
    -- CALCULATOR does not rebuild item-granted skill groups like MAIN does.
    -- Do not rate a stale main skill after removing its source.
    local groups = build.skillsTab and build.skillsTab.socketGroupList
    local group = groups and groups[build.mainSocketGroup]
    if group and group.slot == slotName and group.sourceItem then
        local gem = group.gemList[1]
        local matched = false
        for _, grant in ipairs(item.grantedSkills or {}) do
            if gem and grant.skillId == gem.skillId and grant.level == gem.sourceLevel then
                matched = true
                break
            end
        end
        if not matched then return text("主技能来源改变", "Main skill changed") end
    end
end

function Rules.conflict(build,slotName,skill,set)
    local env=build.calcsTab.mainEnv
    local current=env and env.player and env.player.mainSkill
    if not current then return end
    local before,old=skillData(current)
    local after,flags=skillData(skill)
    if not after or (before and before.id~=after.id) or (set and set~=env.weaponSet) then
        return text("主技能或武器组改变","Skill or weapon set changed")
    end
    if flags.disable or skill.disableReason then
        return text("武器不符合主技能要求","Incompatible with main skill")
    end
    if slotName:match("^Weapon 1") and old.weapon1Attack and not flags.weapon1Attack then
        return text("主手不能用于主技能","Main hand cannot use this skill")
    end
end

-- Name searches are also used to look up off-build gear. Only filter
-- recommendations and items explicitly requested as currently usable.
function Rules.filtering(db)
    return db.dbType=="UNIQUE" and
        (db.sortDetail and db.sortDetail.stat or db.controls.requirement.selIndex==4)
end

function Rules.handItem(item)
    local slot=item:GetPrimarySlot()
    return slot=="Weapon 1" or slot=="Weapon 2" or slot=="Focus"
end

-- The item database pools every equippable slot. Check the *requested*
-- hand on the skill's weapon set before any damage or defence comparison.
-- A sceptre can be a useful off-hand without being a valid main hand.
function Rules.hands(db,item)
    local tab=db.itemsTab
    local build=tab.build
    local calcs=build.calcsTab
    local set=calcs.mainEnv and calcs.mainEnv.weaponSet or tab.activeItemSet.weaponSet
    local requested=db.slotList[db.controls.slot.selIndex]
    local valid={}
    for _,hand in ipairs({"Weapon 1","Weapon 2"}) do
        local name=weaponSetSlotName(hand,set)
        local slot=tab.slots[name]
        if (db.controls.slot.selIndex==1 or requested==hand) and slot and not slot.inactive
                and tab:IsItemValidForSlot(item,name) and not Rules.lostSource(build,item,name) then
            -- initEnv resolves the skill and its weapon requirements. The
            -- original sorter still computes the actual metric, including Full DPS.
            local env=calcs.calcs.initEnv(build,"CALCULATOR",{repSlotName=name,repItem=item})
            if not Rules.conflict(build,name,env.player.mainSkill,env.weaponSet) then
                valid[hand]=true
            end
        end
    end
    return valid
end

function Rules.label(item,hands)
    local hand=""
    if hands and hands["Weapon 1"]~=hands["Weapon 2"] then
        hand=hands["Weapon 1"] and text("主手·","Main · ") or text("副手·","Off · ")
    end
    local kind=ZhCN.active and ZhCN.translate(item.type) or item.type
    return hand..kind
end

return Rules
