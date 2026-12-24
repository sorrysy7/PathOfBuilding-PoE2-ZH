-- This is a per-process, reversible extension to the original skill
-- constructor and skill modifiers. The original modules remain unchanged.
local Rules=LoadModule("Adapter/CalcFixes/Rules")
local Fix={id="calc-fixes"}
local function L(zh,en) return ZhCN.active and zh or en end
local function refresh(app)
    local build=app.mode=="BUILD" and app.modes.BUILD
    if build then
        build.configTab:BuildModList()
        build.buildFlag=true
        for _,entry in pairs(build.compareTab and build.compareTab.compareEntries or {}) do
            if entry.configTab then entry.configTab:BuildModList() end
            entry.buildFlag=true
        end
    end
end

-- Tolerant Equipment already has both native immunity mods. Only provide
-- the missing comparison. Never add immunity mods or override native input.
local function helmetConditions(env)
    local db=env.modDB
    local helm=env.player.itemList and env.player.itemList.Helmet
    if not helm or not helm.GetArmourDataValue then return end
    local armourKey,evasionKey="HelmetArmourHigherThanEvasion","HelmetEvasionHigherThanArmour"
    if db.conditions[armourKey]~=nil or db.conditions[evasionKey]~=nil
        or db:Flag(nil,"Condition:"..armourKey,"Condition:"..evasionKey) then return end
    local armour=helm:GetArmourDataValue("Armour",env.player.level)
    local evasion=helm:GetArmourDataValue("Evasion",env.player.level)
    if armour>evasion then db.conditions[armourKey]=true end
    if evasion>armour then db.conditions[evasionKey]=true end
end

-- In 0.28 the attack weapon table omits sceptres. CalcSetup treats every
-- unknown replacement as two-handed and drops the Focus from previews.
-- Give only this calculation a private lookup and restore it on errors too.
local function previewHands(init)
    return function(build,mode,override,specEnv)
        local base=override and override.repItem and override.repItem.base
        if mode~="CALCULATOR" or not base or base.type~="Sceptre" or not (base.tags and base.tags.onehand)
            or not (override.repSlotName or ""):match("^Weapon 1") then
            return init(build,mode,override,specEnv)
        end
        local target=specEnv and specEnv.env or build
        local original=target.data
        if original.weaponTypeInfo.Sceptre then return init(build,mode,override,specEnv) end
        local types=setmetatable({Sceptre={oneHand=true,melee=false,flag="Sceptre"}},{__index=original.weaponTypeInfo})
        target.data=setmetatable({weaponTypeInfo=types},{__index=original})
        local ok,env,player,enemy,minion=pcall(init,build,mode,override,specEnv)
        target.data=original
        if not ok then error(env,0) end
        env.data=original
        return env,player,enemy,minion
    end
end

function Fix:verified()
    if self.manager.engine~="0.28.0" then return false end
    local f=io.open("Modules/CalcActiveSkill.lua","rb")
    if not f then return false end
    local bytes=f:read("*a")
    f:close()
    return require("sha2").sha256(bytes)=="eb3f69cb876a101ff96f92cb92e11b3e616b98174fd69cac6992785c7d617217"
end

function Fix:init(app,manager)
    self.app,self.manager,self.targets,self.rows,self.count=app,manager,{},{},0
    if not self:verified() then self.unknown=true return end
    self.mageblood=LoadModule("Adapter/CalcFixes/Mageblood").install(app,manager)
    local calcs=require("Modules.CalcBase")
    require("Modules.CalcActiveSkill")
    local create=assert(calcs.createActiveSkill)
    -- Nothing matching a patch is not evidence of an upstream fix.
    -- Only announce retirement for a complete, verified set of native flags.
    local native,total=0,0
    for _,rule in ipairs(Rules.list) do
        local gem=data.skills[rule[1]]
        for index=1,#rule-2 do
            total=total+1
            local part=gem and gem.statSets and gem.statSets[index]
            if part and part.baseFlags and part.baseFlags.melee then native=native+1 end
            if Rules.missing(create,gem,rule,index) then
                if not self.targets[gem.id] then
                    self.rows[#self.rows+1]=gem
                    self.targets[gem.id]={}
                end
                self.targets[gem.id][index]=gem.statSets[index]
                self.count=self.count+1
            end
        end
    end
    self.gains=app.zhGains
    if total>0 and native==total and self.count==0 then
        self.retiredParts=native
        self.summary={"近战补丁已自动停用。法师之血和条件天赋仍需此插件。",
            "Melee fix off automatically. Keep enabled for Mageblood and passives."}
        self.warning=manager:guard(self.id,function(build)
            if Rules.manual(build) then
                return L("剔骨已由原版计算。请检查「配置 → 自定义词缀」中的旧补偿，以免重复加伤。",
                    "Eviscerate now uses native melee damage. Check Configuration > Custom Modifiers for old compensation.")
            end
        end)
        modLib.zhMeleeWarning=self.warning
    end
    self.calcs=calcs
    require("Modules.CalcSetup")
    self.initEnv=assert(calcs.initEnv)
    self.initHook=previewHands(self.initEnv)
    calcs.initEnv=self.initHook
    -- In 0.28 all 28 audited strikes carry native melee flags. Do not
    -- wrap the constructor merely because conditional passives are active.
    if self.count>0 then
        local apply=manager:guard(self.id,Rules.apply)
        self.hook=function(effect,supports,env,actor,group,summon,...)
            local skill=create(effect,supports,env,actor,group,summon,...)
            if not summon and effect and effect.grantedEffect and self.targets[effect.grantedEffect.id] then
                apply(self.targets,effect,env)
            end
            return skill
        end
        self.original=create
        calcs.createActiveSkill=self.hook
    end
    if self.gains then
        self.gains.enabled=true
        local perform=calcs.perform
        local check=manager:guard(self.id,helmetConditions)
        self.perform=perform
        self.performHook=function(env,...)
            if env.modDB.mods.BleedImmune or env.modDB.mods.PoisonImmune then check(env) end
            return perform(env,...)
        end
        calcs.perform=self.performHook
    end
    refresh(app)
end

function Fix:shutdown()
    if modLib.zhMeleeWarning==self.warning then modLib.zhMeleeWarning=nil end
    if self.gains then self.gains.enabled=false end
    if self.calcs and self.calcs.perform==self.performHook then self.calcs.perform=self.perform end
    if self.calcs and self.calcs.initEnv==self.initHook then self.calcs.initEnv=self.initEnv end
    if self.mageblood then self.mageblood:shutdown() end
    if self.hook and self.calcs.createActiveSkill==self.hook then
        self.calcs.createActiveSkill=self.original
    end
    if self.calcs then refresh(self.app) end
end

local variants={
    Melee1HSwordPlayer={"单手剑","One hand sword"}, Melee2HSwordPlayer={"双手剑","Two hand sword"},
    MeleeSwordSwordPlayer={"双持剑","Dual swords"}, MeleeSwordShieldPlayer={"剑与盾","Sword and shield"},
    MeleeDaggerPlayer={"单持匕首","Single dagger"}, MeleeDaggerDaggerPlayer={"双持匕首","Dual daggers"},
}

function Fix:open(page)
    local app=self.app
    local c,anchor={},{"TOPLEFT",nil,"TOPLEFT"}
    local function label(x,y,size,text)
        return new("LabelControl"):LabelControl(anchor,{x,y,0,size},text)
    end
    local function button(x,y,w,text,action)
        return new("ButtonControl"):ButtonControl(anchor,{x,y,w,24},text,action)
    end
    local build=app.mode=="BUILD" and app.modes.BUILD
    local skill=build and build.calcsTab.mainEnv and build.calcsTab.mainEnv.player.mainSkill
    local effect=skill and skill.activeEffect
    local gem=effect and effect.grantedEffect
    local part=effect and effect.statSet
    local manual=build and Rules.manual(build)
    local status
    if self.unknown then
        status=L("原版计算代码已变化，暂停修复。","Unverified engine. No fixes applied.")
    elseif self.retiredParts and manual then
        status=L("原版已支持剔骨。请在配置中停用旧的手动补偿。","Eviscerate is supported. Disable old custom compensation.")
    elseif self.retiredParts then
        status=L("原版已接管 "..self.retiredParts.." 个近战段，近战补丁已自动停用。",
            "Native support for "..self.retiredParts.." melee parts. Melee fix disabled automatically.")
    elseif self.count==0 then
        status=L("未匹配到需修复的近战段，沿用原版判定。","No matching melee parts. Using native flags.")
    elseif manual then
        status=L("检测到手动补偿，已跳过剔骨。请在配置中停用临时词缀。","Manual override detected. Disable the temporary Eviscerate modifiers.")
    elseif gem and part and self.targets[gem.id] and self.targets[gem.id][part.index] then
        status=L("当前主技能已补齐近战判定。","Melee flag restored for this skill.").."    "..(ZhCN.active and ZhCN.translate(gem.name) or gem.name)
    elseif build then
        status=L("当前主技能无需此修复。","No override for the current skill.")
    else
        status=L("进入构筑后可查看当前主技能状态。","Open a build to check the current skill.")
    end
    c.status=label(22,32,17,((manual or self.unknown) and "^xFFAE70" or "^x84D6A5")..status)
    c.info=label(22,60,15,"^8"..L("原版已有近战判定时自动跳过。","Existing melee flags are respected.")..
        L("    本版共匹配 ","    Matched parts  ")..self.count..L(" 段。",""))
    if app.zhGainsFailed then
        c.info.label="^xFFAE70"..L("条件天赋加载失败，已保留原版计算。","Conditional passives unavailable. Using native modifiers.")
    elseif self.retiredParts and self.mageblood and self.gains then
        c.info.label="^8"..L("请保留计算修复，法师之血、权杖试穿和条件天赋仍在使用。",
            "Keep Calculation fixes enabled for Mageblood, sceptres and passives.")
    elseif self.gains then
        c.info.label="^8"..L("原版已实现时自动跳过。近战判定 ","Native support takes priority. Melee parts  ")..
            self.count..L(" 段，条件天赋 ","    Conditional passives  ")..self.gains.count..L(" 条。","")
    end
    local per=7
    local pages=math.max(1,math.ceil(#self.rows/per))
    page=type(page)=="number" and page or 1
    local actionsY=self.count==0 and 160 or 320
    if self.count>0 then
        c.scope=label(22,94,16,"^xD7C599"..L("技能","Skill"))
        c.weapon=label(225,94,16,"^xD7C599"..L("武器类型","Weapon type"))
        c.parts=label(435,94,16,"^xD7C599"..L("补齐段号 / 总段数","Parts / total"))
    elseif self.gains then
        c.scope=label(22,94,16,"^xD7C599"..L("在「配置」中启用当前天赋的战斗条件。","Set combat conditions for your allocated passives in Configuration."))
        local tab=build and build.configTab
        local config=tab and tab.configSets[tab.activeConfigSetId]
        local input=config and config.input
        if input and input.conditionZhLowHit8 and not (input.conditionLowLife and input.conditionBeenHitRecently) then
            -- The old eight-second event is not equivalent to two global conditions.
            c.example=label(22,121,15,"^xFFAE70"..L("旧版低血受击选项已停用。请按实际情况设置「低血」和「近期被击中」。","Old low-life hit option retired. Review Low Life and Hit Recently."))
        else
            c.example=label(22,121,15,"^8"..L("例如，分配对应天赋后，可选择技能是否消耗了狂怒球。","For example, specify whether the skill consumed a Frenzy Charge."))
        end
    end
    for i=1,per do
        local g=self.rows[(page-1)*per+i]
        if g then
            local y=124+(i-1)*27
            local indices={}
            for j in ipairs(g.statSets) do
                if self.targets[g.id][j] then indices[#indices+1]=j end
            end
            local current=gem and gem.id==g.id and part and self.targets[g.id][part.index]
            local paused=manual and g.id=="EvisceratePlayer"
            local color=paused and "^xFFAE70" or current and "^x84D6A5" or "^7"
            c["name"..i]=label(22,y,16,color..(ZhCN.active and ZhCN.translate(g.name) or g.name))
            local types=g.weaponTypes or {}
            local kind=variants[g.id] and L(unpack(variants[g.id]))
                or types.Dagger and L("匕首","Dagger")
                or g.id=="CyclonePlayer" and L("双持剑 / 双手剑","Dual swords / 2H sword")
                or g.id=="GladiatorsProwessPlayer" and L("双持剑","Dual swords")
                or types["One Hand Sword"] and L("单手剑 / 双手剑","1H / 2H sword")
                or L("双手剑","Two hand sword")
            c["id"..i]=label(225,y,15,"^8"..kind)
            c["part"..i]=label(435,y,15,color..(paused and L("手动补偿","Manual") or
                (table.concat(indices,", ").." / "..#g.statSets)))
        end
    end
    local function close() app:ClosePopup() end
    local function go(n) close() self:open(n) end
    if pages>1 then
        c.prev=button(22,actionsY,82,L("上一页","Prev"),function() go(page-1) end)
        c.prev.enabled=page>1
        c.next=button(176,actionsY,82,L("下一页","Next"),function() go(page+1) end)
        c.next.enabled=page<pages
        c.page=label(122,324,16,page.." / "..pages)
    end
    local env=build and build.calcsTab.mainEnv
    if self.gains and env then
        local function search(text)
            close()
            build.viewMode="CONFIG"
            local controls=build.configTab.controls
            controls.scrollBar.offset=0
            controls.search:SetText(text,true)
        end
        c.conditions=button(272,actionsY,100,L("条件天赋","Passives"),function()
            search(L("条件天赋","Passive conditions"))
        end)
        c.conditions.tooltipText=L("按当前生效天赋筛选。可点显示所有配置预览其他条件。",
            "Filter settings for your passives. Show all configurations to preview other conditions.")
        if self.gains.charges>0 and env.conditionsUsed and env.conditionsUsed.ZhSkillConsumedFrenzy then
            c.frenzy=button(380,actionsY,100,L("狂怒球配置","Frenzy"),function()
                search(L("狂怒球","Frenzy Charge"))
            end)
        end
    end
    c.close=button(494,actionsY,92,L("关闭","Close"),close)
    self.manager:popup(self.id,608,actionsY+48,L("计算修复","Calculation fixes"),c,nil,nil,"close")
end
return Fix
