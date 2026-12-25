-- Projection of one applied Squire loadout into a native calculation.
-- Nothing is added to the game's own DPS, item sets or minion actors.
local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local Damage=LoadModule("Adapter/CalcFixes/SquireDamage")
local Skills=LoadModule("Adapter/CalcFixes/SquireSkills")
local Owner=LoadModule("Adapter/CalcFixes/SquireOwner")
local Live={}
local function L(zh,en) return ZhCN.active and zh or en end

-- A name-only export cannot pass FindSkillGem: the engine deliberately
-- omits tree skills from gem searches. Resolve only an actual allocated
-- grant. CalcSetup can then merge an old empty generated group itself.
function Live.resolve(build)
    local skill=build.data and build.data.skills.SquireCompanionPlayer
    local spec,tab=build.spec,build.skillsTab
    if not (skill and skill.fromTree and spec and tab and tab.socketGroupList) then return end
    local unresolved
    for _,group in ipairs(tab.socketGroupList) do
        local first=group.gemList and group.gemList[1]
        if first and not first.skillId and not first.gemId and not first.grantedEffect
            and (first.nameSpec==skill.name or first.nameSpec=="召唤侍从") then
            if unresolved then return end
            unresolved=group
        end
    end
    if not unresolved then return end
    for _,node in pairs(spec.allocNodes or {}) do
        -- node.grantedSkills is populated *during* CalcSetup, too late
        -- on the first pass of a new build. Inspect the parsed grant.
        for _,mod in ipairs(node.modList or {}) do
            if mod.name=="ExtraSkill" and mod.type=="LIST" and mod.value.skillId==skill.id
                and (not unresolved.source or unresolved.source=="Tree:"..node.id) then
                unresolved.gemList[1].skillId=skill.id
                tab:ProcessSocketGroup(unresolved)
                return
            end
        end
    end
end

-- Shared by explicit F6 Apply and the importer. A local save reopened
-- with a different main skill must retain that choice.
function Live.focus(build,requireAttack)
    if Owner.native(build) then return end
    Live.resolve(build)
    local set=build.itemsTab.activeItemSet.weaponSet
    local best,score
    for index,group in ipairs(build.skillsTab.socketGroupList) do
        if group.enabled~=false and group["set"..set]~=false
                and not (group["set"..set]==nil and group.usingSkillSet and group.usingSkillSet~=set) then
            local squire,attack
            for _,gem in ipairs(group.gemList or {}) do
                if gem.enabled~=false then
                    local id=gem.skillId or gem.gemData and gem.gemData.grantedEffectId
                    if id=="SquireCompanionPlayer" then squire=true end
                    local e=Skills.entry(gem)
                    if e and not e.support and not e.unsupported then attack=true end
                end
            end
            local value=(attack and 2 or 0)+(build.mainSocketGroup==index and 1 or 0)
            if squire and (attack or not requireAttack) and (not best or value>score) then best,score=index,value end
        end
    end
    if best then
        build.mainSocketGroup=best
        build.buildFlag=true
        return true
    end
end

-- Only these settings belong to the encounter. Everything else starts from
-- the *candidate's* Knight, including the gems in the selected skill group.
local combat={hits=true,spins=true,waves=true,uptime=true,ailments=true,weakness=true,haste=true,
    res=true,chaosRes=true,reduction=true,shock=true,near=true,link=true,isolated=true,
    banner=true,intimidate=true,onslaught=true,levels=true,rage=true,syncCombat=true,enemyNear=true}

function Live.available(plan,key)
    return not plan.x.syncCombat or not plan.combat or plan.combat[key]~=false
end

function Live.locked(plan,key)
    return plan.manualCombat~=nil and plan.manualCombat[key]~=nil
end

-- Synchronisation is a temporary overlay. Save the requested manual state
-- even for false/zero so removing an effect or switching back to an active
-- weapon set restores the exact scenario the player had chosen.
function Live.sync(plan,enabled)
    local x,state=plan.x,plan.combat
    for key,v in pairs(plan.manualCombat or {}) do x[key]=v end
    plan.manualCombat=nil
    x.fireRes,x.coldRes,x.lightRes=nil,nil,nil
    x.syncCombat=not not (enabled and state)
    if not x.syncCombat then return end
    plan.manualCombat={}
    local function apply(key,v)
        plan.manualCombat[key]=x[key]
        x[key]=v
    end
    for key,v in pairs(state.values) do apply(key,v) end
    x.fireRes,x.coldRes,x.lightRes=state.fireRes,state.coldRes,state.lightRes
    if not state.banner then apply("banner",false) end
    if not state.link then apply("link",false) end
end

local function inputs(o)
    local x=Damage.owner(o)
    x.whirlLv=o.whirlLv or 0
    x.bellLv=o.bellLv or 1
    x.quality=o.quality or 0
    x.bell=o.bellLv~=nil
    return x
end

function Live.bind(plan,o,fresh)
    fresh=fresh or plan.fresh
    plan.fresh=nil
    local x=inputs(o)
    plan.origin=copyTable(x,true)
    plan.bellMissing=not o.bellLv
    if fresh then
        plan.adjust={}
        plan.manualCombat=nil
        x.near=true
        x.syncCombat=true
    else
        for key in pairs(combat) do x[key]=plan.x[key] end
        for key,v in pairs(plan.adjust or {}) do
            if not combat[key] and plan.origin[key]~=nil then
                if type(v)=="boolean" then x[key]=v
                else x[key]=Plan.number(key,x[key]+v) or 0 end
            end
        end
        if not o.whirlLv and plan.adjust and plan.adjust.manualWhirl then
            x.whirlLv=plan.adjust.manualWhirl
        end
        if plan.bellMissing and plan.adjust and plan.adjust.manualBell then
            x.bellLv=plan.adjust.manualBell
            x.quality=plan.adjust.manualQuality or 0
        end
    end
    plan.x,plan.source,plan.notes=x,"owner",o.notes
    plan.build,plan.skills,plan.supports=o.build,o.skills,o.supports
    plan.selectedId=o.selectedId
    if fresh then plan.action,plan.part,plan.extraActions=nil,nil,0 end
    plan.combat=o.combat
    Live.sync(plan,x.syncCombat)
end

function Live.capture(plan)
    if not plan.origin then return end
    local adjust={}
    if plan.bellMissing and plan.x.bell then
        adjust.manualBell,adjust.manualQuality=plan.x.bellLv,plan.x.quality
    end
    for key,base in pairs(plan.origin) do
        local v=plan.x[key]
        if not combat[key] and v~=base and not (plan.bellMissing and (key=="bellLv" or key=="quality")) then
            if type(v)=="boolean" then adjust[key]=v
            elseif key=="whirlLv" and base==0 then adjust.manualWhirl=v
            else adjust[key]=v-base end
        end
    end
    plan.adjust=adjust
end

function Live.calculate(env)
    if not env.build or env.build.zhSquireActor then return end
    local player=env.player
    local skill=player and player.mainSkill
    local effect=skill and skill.activeEffect
    if not (effect and effect.grantedEffect and player.output) then return end
    if effect.grantedEffect.id~="SquireCompanionPlayer" then
        local found
        for _,gem in ipairs(skill.socketGroup and skill.socketGroup.gemList or {}) do
            if gem.skillId=="SquireCompanionPlayer" then found=true break end
        end
        if not found then return end
    end
    local build=env.build.zhSquireSource or env.build
    local o=Owner.read(build,env)
    if o.native or not o.selected then return end
    local out=player.output
    out.SquireActive=true
    local plan=Plan.load(build)
    if not plan or not build.itemsTab then
        out.SquireNote=L("缺侍从装备 · F6 粘贴并应用","F6: apply a loadout")
        return
    end
    Live.bind(plan,o,false)
    local items,missing=Plan.items(plan,build.itemsTab)
    if missing then
        out.SquireNote=L("F6 重选缺失装备","F6: replace missing gear")
        return
    end
    local result,_,why=Plan.evaluate(plan,items)
    if not result then
        out.SquireNote="F6 · "..(why or L("检查侍从技能","Check skills"))
        return
    end
    out.SquireSkillId=result.id
    out.SquireStr=result.str
    out.SquireRotation=result.rotation
    out.SquireHitDPS=result.hitDPS
    out.SquireDotDPS=result.dotDPS
    out.SquireActionName=result.name
    out.SquireActionPart=result.partName
    out.SquireDPS=result.total
    out.SquireWhirlDPS=result.whirlDPS
    out.SquireImpactDPS=result.impactDPS
    out.SquireWaveDPS=result.waveDPS
    for slot,id in pairs(plan.refs) do
        if id==-1 and items[slot] then out.SquireExample=true break end
    end
end

-- Use stock formatting, separators, percent-per-point and defensive rows.
-- Never change displayStats itself: it also drives native XML export.
function Live.stats(build,stats,out,other)
    if stats~=build.displayStats or not out.SquireActive then return stats end
    local rows={}
    if not other then
        local list=build.controls.statBox.list
        local header=out.SquireNote or (out.SquireExample and L("含示例装备 · F6 修改","Example gear · F6") or L("单体估算 · F6 配装","Single target · F6"))
        if out.SquireActionName and not out.SquireRotation and not out.SquireExample then
            local name=ZhCN.active and ZhCN.translate(out.SquireActionName) or out.SquireActionName
            local part=out.SquireActionPart
            if part and part~=out.SquireActionName and ZhCN.active then
                local text=Skills.partName(part)
                if #text<=15 then name=name.." · "..text end
            end
            header=name..L(" · 单项估算 · F6"," · one action · F6")
        end
        table.insert(list,{height=18,align="CENTER_X",x=140,"^xE5C484"..header})
    end
    if out.SquireDPS and (not other or other.SquireDPS) then
        rows[1]={stat="SquireDPS",label=L("侍从秒伤（估）","Squire DPS (est.)"),fmt=".1f",
            color="^x86DEC0",compPercent=true,condFunc=function() return true end}
        if not other and out.SquireHitDPS then
            rows[2]={stat="SquireHitDPS",label=L("击中秒伤","Hit DPS"),fmt=".1f"}
            rows[3]={stat="SquireDotDPS",label=L("持续秒伤","DoT DPS"),fmt=".1f"}
        elseif not other then
            rows[2]={stat="SquireWhirlDPS",label=L("旋风击","Whirling Assault"),fmt=".1f"}
            rows[3]={stat="SquireImpactDPS",label=L("落钟冲击","Bell impact"),fmt=".1f"}
            rows[4]={stat="SquireWaveDPS",label=L("风雷钟震波","Bell waves"),fmt=".1f"}
        end
    end
    if not other then rows[#rows+1]={} end
    local keep=false
    for _,row in ipairs(stats) do
        if row.stat=="ManaCost" then keep=true end
        if row.stat=="FullDPS" then break end
        if keep then rows[#rows+1]=row end
    end
    return rows
end

return Live
