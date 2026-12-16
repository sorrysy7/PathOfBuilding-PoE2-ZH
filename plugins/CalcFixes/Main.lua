-- This is a per-process, reversible extension to the original skill
-- constructor. The core on disk, gem data and the user's XML are untouched.
local Rules=LoadModule("Adapter/CalcFixes/Rules")
local Fix={id="calc-fixes"}
local function L(zh,en) return ZhCN.active and zh or en end
local function refresh(app)
    local build=app.mode=="BUILD" and app.modes.BUILD
    if build then
        build.buildFlag=true
        for _,entry in pairs(build.compareTab and build.compareTab.compareEntries or {}) do
            entry.buildFlag=true
        end
    end
end

function Fix:verified()
    if self.manager.engine~="0.26.0" then return false end
    local f=io.open("Modules/CalcActiveSkill.lua","rb")
    if not f then return false end
    local bytes=f:read("*a")
    f:close()
    return require("sha2").sha256(bytes)=="21d5f22aaa159ed9e24ef8018741516c14499cc83ee53177184053ad49b7361b"
end

function Fix:init(app,manager)
    self.app,self.manager,self.targets,self.rows,self.count=app,manager,{},{},0
    if not self:verified() then self.unknown=true return end
    local calcs=require("Modules.CalcBase")
    require("Modules.CalcActiveSkill")
    local create=assert(calcs.createActiveSkill)
    for _,rule in ipairs(Rules.list) do
        local gem=data.skills[rule[1]]
        for index=1,#rule-2 do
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
    if self.count==0 then return end
    local apply=manager:guard(self.id,Rules.apply)
    self.hook=function(effect,supports,env,actor,group,summon,...)
        local skill=create(effect,supports,env,actor,group,summon,...)
        if not summon and effect and effect.grantedEffect and self.targets[effect.grantedEffect.id] then
            apply(self.targets,effect,env)
        end
        return skill
    end
    self.calcs,self.original=calcs,create
    calcs.createActiveSkill=self.hook
    refresh(app)
end

function Fix:shutdown()
    if self.calcs and self.calcs.createActiveSkill==self.hook then
        self.calcs.createActiveSkill=self.original
        refresh(self.app)
    end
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
    elseif self.count==0 then
        status=L("未发现需要补齐的近战判定。","No missing melee flags detected.")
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
    local per=7
    local pages=math.max(1,math.ceil(#self.rows/per))
    page=type(page)=="number" and page or 1
    c.scope=label(22,94,16,"^xD7C599"..L("技能","Skill"))
    c.weapon=label(225,94,16,"^xD7C599"..L("武器类型","Weapon type"))
    c.parts=label(435,94,16,"^xD7C599"..L("补齐段号 / 总段数","Parts / total"))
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
    c.prev=button(22,320,82,L("上一页","Prev"),function() go(page-1) end)
    c.prev.enabled=page>1
    c.next=button(176,320,82,L("下一页","Next"),function() go(page+1) end)
    c.next.enabled=page<pages
    c.page=label(122,324,16,page.." / "..pages)
    c.close=button(494,320,92,L("关闭","Close"),close)
    self.manager:popup(self.id,608,368,L("计算修复","Calculation fixes"),c,nil,nil,"close")
end
return Fix
