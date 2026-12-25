local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local Damage=LoadModule("Adapter/CalcFixes/SquireDamage")
local PasteGear=LoadModule("Adapter/CalcFixes/SquirePaste")
local Owner=LoadModule("Adapter/CalcFixes/SquireOwner")
local Live=LoadModule("Adapter/CalcFixes/SquireLive")
local Skills=LoadModule("Adapter/CalcFixes/SquireSkills")
local Equipment=LoadModule("Adapter/GearAdvisor/Equipment")
local P={id="squire-dps"}
local function L(zh,en) return ZhCN.active and zh or en end
local function title() return L("侍从 2.0   /   装备与伤害","Knight   /   Squire gear and damage") end
local gold,mint,amber="^xE5C484","^x86DEC0","^xFFB271"
local tl={"TOPLEFT",nil,"TOPLEFT"}
local fmt=string.format
local names={"主手","副手","头盔","胸甲","手套","鞋子"}
local short={"Main","Off","Helm","Body","Gloves","Boots"}
local sampleNames={"邪恶节杖（长杖）",nil,"邪眼之冠","铁腕","马雷格罗的血染手套","踏趾鞋"}
local function current(self)
    local b=self.app.mode=="BUILD" and self.app.modes.BUILD
    return b and b.itemsTab and b.savers and b.itemsTab.activeItemSet and b or nil
end
function P:init(app,manager)
    self.app,self.manager=app,manager
    self.calcs=require("Modules.CalcBase")
    self.update=manager:guard(self.id,Live.calculate)
    self.calcs.zhSquire=self.update
    self.resolve=manager:guard(self.id,Live.resolve)
    modLib.zhResolveSquire=self.resolve
    self.stats=manager:guard(self.id,Live.stats)
    modLib.zhSquireStats=self.stats
    -- Power reports, native unique rankings and anoints share this accessor.
    -- Leave explicit Full DPS groups and all player output fields intact.
    self.power=data.powerStatList.GetFromOutput
    self.metric=function(out,stat,...)
        if out.SquireActive and (stat.stat=="CombinedDPS" or stat.stat=="TotalDPS"
            or stat.stat=="FullDPS" and out.FullDPS==nil) then
            return out.SquireDPS or 0
        end
        return self.power(out,stat,...)
    end
    data.powerStatList.GetFromOutput=self.metric
    local b=current(self)
    if b then b.buildFlag=true end
end
local function detach(self)
    if self.tab then self.tab.controls.zhSquire=nil end
    self.tab,self.plan,self.popup,self.reveal,self.baseline=nil,nil,nil,nil,nil
    self.items,self.result,self.gear=nil,nil,nil
end
function P:shutdown()
    if self.calcs and self.calcs.zhSquire==self.update then self.calcs.zhSquire=nil end
    if modLib.zhResolveSquire==self.resolve then modLib.zhResolveSquire=nil end
    if modLib.zhSquireStats==self.stats then modLib.zhSquireStats=nil end
    if data.powerStatList.GetFromOutput==self.metric then data.powerStatList.GetFromOutput=self.power end
    local b=current(self)
    if b then b.buildFlag=true end
    detach(self)
end
function P:tick()
    local b=current(self)
    local tab=b and b.itemsTab
    if self.tab~=tab then
        detach(self)
        if not tab then return end
        self.tab=tab
        self.plan=Plan.load(b)
        local c=tab.controls
        c.zhSquire=new("ButtonControl"):ButtonControl({"RIGHT",c.setSelect,"LEFT"},{-68,0,54,20},
            function() return L("侍从","Squire") end,self.manager:guard(self.id,function() self.manager:open(self.id) end))
        c.zhSquire.tooltipText=function() return title().."  [F6]" end
    end
    if tab and (self.plan or b.savers.SquirePlan) then Plan.checkRefs(self.plan,tab) end
    if tab and self.reveal and not self.app.popups[1] and Equipment.reveal(tab,self.reveal) then self.reveal=nil end
end

local function num(n)
    if not n then return "-" end
    if n>=100000 and ZhCN.active then return fmt("%.2f 万",n/10000) end
    return fmt("%.0f",n)
end
local function tr(s) return ZhCN.active and ZhCN.translate(s) or s end
local function itemLabel(item)
    return tr(item.title or item.name or item.baseName):gsub("[\r\n]"," ")
end
local function label(x,y,s,h)
    return new("LabelControl"):LabelControl(tl,{x,y,0,h or 16},s)
end
local function btn(x,y,w,s,fn)
    return new("ButtonControl"):ButtonControl(tl,{x,y,w,25},s,fn)
end

-- Field ranges are also checked when loading an XML snapshot.
local ownerFields={
    {"life","骑士生命","Life"},{"str","转给伙伴的力量","Shared STR"},
    {"squireLv","召唤侍从等级","Squire level"},{"gemStr","宝石额外力量","STR from gems"},
    {"inc","常驻增伤 %","Damage %"},{"speed","常驻攻速 %","Speed %"},
    {"critInc","暴率提高 %","Crit chance %"},{"gainCold","额外冰霜 %","Extra cold %"},
    {"gainChaos","额外混沌 %","Extra chaos %"},{"heartDmg","每百血增伤 %","Dmg / 100 life"},
    {"heartCrit","每百血暴率 %","Crit / 100 life"},{"nearInc","在场增伤 %","Near damage %"},
    {"nearSpeed","在场攻速 %","Near speed %"},{"nearCrit","在场暴率 %","Near crit %"},
    {"nearFire","在场火焰均值","Near fire"},{"nearLight","在场闪电均值","Near lightning"},
    {"nearGain","在场额外元素 %","Near gain %"},{"bannerPct","战旗加成 %","Banner %"},
    {"linkFire","羁绊火焰均值","Link flat fire"},{"linkPct","羁绊生命比例 %","Link life %"},
}
local battleFields={
    {"whirlLv","旋风击基础等级","Assault level"},{"bellLv","风雷钟基础等级","Bell level"},
    {"hits","每次对敌命中数","Hits per spin"},{"spins","每轮最少旋风击","Min spins / cycle"},
    {"waves","每钟有效震波数","Waves / bell"},{"quality","钟品质 %","Bell quality %"},
    {"uptime","输出时间占比 %","Uptime %"},{"ailments","钟上异常种数","Bell ailments"},
    {"weakness","暴击弱点层数","Crit weakness"},{"haste","额外攻速 %","Extra speed %"},
    {"res","有效元素抗性 %","Element res %"},{"chaosRes","有效混沌抗性 %","Chaos res %"},
    {"reduction","物理减伤 %","Phys reduction %"},{"shock","感电承伤 %","Shock taken %"},
    {"rage","侍从怒气层数","Squire Rage"},
}
local toggles={
    {"near","侍从在骑士范围内","Near Knight"},{"link","圣焰羁绊","Fire link"},{"bell","使用风雷钟","Use bell"},
    {"feeding","狂噬 II","Feeding II"},{"giant","巨型化","Gigantic"},{"siege","沃拉娜的围城","Vorana"},
    {"isolated","目标孤立","Isolated"},{"banner","战旗范围内","Banner"},{"intimidate","威吓","Intimidated"},
    {"onslaught","猛攻","Onslaught"},{"levels","装备技能等级","Gear levels"},
    {"enemyNear","敌人在侍从范围内","Enemy near Squire"},
}

local function refresh(self,b)
    local items,missing=Plan.items(self.plan,b.itemsTab)
    self.items,self.missing=items,missing
    self.result,self.gear,self.reason=Plan.evaluate(self.plan,items)
end

local function nativeNotice(self)
    return self.app:OpenMessagePopup(title(),L("此版本已有侍从计算，请以原版为准。","Use native Squire calculations."))
end

function P:open()
    self:tick()
    local b=current(self)
    if not b then return self.app:OpenMessagePopup(title(),L("请先打开任意流派。","Open a build first.")) end
    if Owner.native(b) then return nativeNotice(self) end
    local o=Owner.read(b)
    local saved=Plan.load(b)
    self.plan=saved or Plan.empty()
    if o.selected or (o.found and self.plan.source=="owner") then
        Live.bind(self.plan,o,not saved)
    end
    refresh(self,b)
    self.baseline=self.baseline or (self.result and self.result.total)
    if self.items["Weapon 1"] and self.plan.skills and #self.plan.skills==0 and self.plan.x.whirlLv<1 then
        self:show(b,2,L("未读到旋风击，请在同组加入宝石，或手填实际等级。","Add Assault in this group or enter its level."))
    else self:show(b,1) end
end

function P:show(b,page,message)
    local plan,tab=self.plan,b.itemsTab
    local x=plan.x
    local native=plan.build~=nil
    local selected=native and Plan.action(plan,self.items)
    local general=native and selected and selected.id~="WhirlingAssaultPlayer"
    local c,invalid={},{}
    local function close() self.app:ClosePopup() end
    local function redraw(n,msg)
        close()
        refresh(self,b)
        self:show(b,n or page,msg)
    end
    local function stat(id,y,fn,h)
        c[id]=label(512,y,function()
            if not self.result or next(invalid) then return "" end
            return fn(self.result,self.gear)
        end,h)
    end
    local function edit(fields)
        for i,row in ipairs(fields) do
            local key=row[1]
            local xx,yy=20+((i-1)%2)*244,92+math.floor((i-1)/2)*(page==2 and 28 or 32)
            c[key.."Label"]=label(xx,yy+3,L(row[2],row[3]),15)
            local separate=key=="res" and x.fireRes~=nil
            local value=separate and L("分项","Split") or tostring(x[key])
            c[key]=new("EditControl"):EditControl(tl,{xx+148,yy,76,22},value,nil,"^%d%.%-",8,function(text)
                local n=Plan.number(key,text)
                invalid[key]=not n or nil
                if n then x[key]=n refresh(self,b) end
            end)
            if Live.locked(plan,key) then
                c[key].enabled=false
                c[key].tooltipText=L("随配置更新，关闭同步可手填。","Disable sync to edit this value.")
            end
            if separate then
                c[key].tooltipText=fmt(L("火 %g%%  冰 %g%%  雷 %g%%","Fire %g%%  Cold %g%%  Lightning %g%%"),x.fireRes,x.coldRes,x.lightRes)
            end
        end
    end
    for i,name in ipairs({L("侍从装备","Equipment"),L("战斗条件","Combat"),L("骑士加成","Owner"),L("计算明细","Details")}) do
        c["page"..i]=btn(20+(i-1)*119,28,110,name,function() if page~=i then redraw(i) end end)
        c["page"..i].locked=page==i
    end
    c.source=label(512,32,gold..(plan.source=="guide" and L("骑士加成  /  攻略示例","Owner  /  Guide example")
        or plan.origin and L("骑士加成  /  随角色更新","Owner  /  Linked")
        or L("骑士加成  /  已存快照","Owner  /  Saved snapshot")))
    c.owner=btn(20,492,125,L("读取当前骑士","Read Knight"),function()
        local o=Owner.read(b)
        if o.native then return nativeNotice(self) end
        if not o.found then return self.app:OpenMessagePopup(title(),L("当前武器组未找到召唤侍从。可先使用攻略示例。","No Squire in this set. You can try the example.")) end
        if #o.skills==0 then
            o.whirlLv=0
            message=L("未读到旋风击，请先在战斗条件填写等级。","Enter the missing Assault level in Combat.")
        end
        Live.bind(plan,o,true)
        plan.x.near=false
        if #o.skills==0 then redraw(2,message)
        else redraw(3,L("请核对加成，战斗增益需重新勾选。","Check the values and enable combat buffs.")) end
    end)
    c.owner.tooltipText=L("保留侍从装备，重置手动修正和战斗条件。应用后骑士加成自动更新。","Refresh bonuses and conditions. Keeps Squire gear.")
    c.reset=btn(153,492,115,L("攻略示例","Example"),function()
        self.plan=Plan.example()
        local o=Owner.read(b)
        if o.found then Live.bind(self.plan,o,true) end
        redraw(1,L("已预览示例装备，应用后会替换当前侍从配装。","Previewing example items. Apply to replace the loadout."))
    end)
    c.reset.tooltipText=L("仅预览攻略装备。找到召唤侍从时读取你的骑士加成。","Reset this preview to the example.")
    c.pin=btn(276,492,107,L("设为基准","Set baseline"),function()
        self.baseline=self.result.total
    end)
    c.pin.enabled=function() return self.result~=nil and not next(invalid) end
    c.apply=btn(582,492,148,L("应用到此流派","Apply to build"),function()
        Live.capture(plan)
        Plan.save(b,plan)
        local active=self.result and plan.origin and (b.calcsTab.mainOutput.SquireActive or Live.focus(b))
        local msg=active and L("已应用。左栏、天赋和装备顾问将显示侍从秒伤。请保存流派。","Applied to Squire. Save the build to keep this loadout.")
            or self.result and L("已保存试算。当前武器组未找到召唤侍从，左栏保持原样。","Plan saved. No Squire in this set, sidebar unchanged.")
            or L("已保存配装，技能或武器尚未匹配，暂不显示秒伤。","Saved. Check the attack and its weapon requirements.")
        redraw(page,msg)
    end)
    local guideOnly=plan.source=="guide" and b.calcsTab.mainOutput.SquireActive
    local real,example=false,false
    for _,id in pairs(plan.refs) do
        if id>0 then real=true elseif id==-1 then example=true end
    end
    c.apply.enabled=function()
        return not guideOnly and not next(invalid) and not self.missing and
            (self.result~=nil or real and not example)
    end
    c.apply.tooltipText=L("有可用的侍从方案时，切换主技能显示侍从秒伤。骑士装备不变。","Show Squire as the main skill if available. Does not change Knight gear.")
    c.close=btn(738,492,94,L("关闭","Close"),close)
    c.notice=label(20,461,function()
        if next(invalid) then return amber..L("请输入有效数值，次数和等级需为整数。","Check inputs. Levels and hit counts must be integers.") end
        if self.missing then return amber..L("列表中的物品已移除或更换了底材。请重新选择带 * 的部位。","Missing or replaced items. Re-select slots marked *.") end
        if guideOnly then return amber..L("正在查看攻略示例。先点「读取当前骑士」再应用。","Guide only. Read Knight before applying.") end
        if message then return mint..message end
        if not next(self.items) then return amber..L("尚无侍从装备。可从物品列表选择，或粘贴英文物品文本。","No gear yet. Select build items or paste English item text.") end
        if self.reason then return amber..self.reason end
        if example then return amber..L("含攻略示例装备。请核对金色部位后再应用。","Includes example gear. Check gold slots before applying.") end
        return "^8"..L("应用后联动左栏、天赋和装备顾问。粘贴的物品会保留在列表中，关闭只放弃试穿。","Apply to update comparisons. Closing discards the preview but keeps added items.")
    end,15)
    if page==1 then
        self:slots(b,c,redraw)
    elseif page==2 then
        c.help=label(20,65,gold..L("按单个目标填写，震波数会按触发间隔限制。","Single target. Bell cooldown limits waves."),15)
        if general then
            c.help=label(20,65,gold..L("仅试算所选技能段，按原版攻速和冷却计算。","One action at native speed and cooldown."),15)
            local fields={}
            for i=7,#battleFields do
                if battleFields[i][1]~="ailments" then fields[#fields+1]=battleFields[i] end
            end
            edit(fields)
            local list={{value=0,label=L("只使用当前技能","This action only")}}
            local seen={[selected.id]=true}
            for _,e in ipairs(plan.skills) do
                if not seen[e.id] and Skills.fits(e,self.items) then
                    seen[e.id]=true
                    list[#list+1]={value=#list,label=fmt(L("另用 %d 种攻击","%d more attacks"),#list)}
                end
            end
            c.recentLabel=label(20,220,L("近 8 秒使用技能","Last 8 seconds"),15)
            c.recent=new("DropDownControl"):DropDownControl(tl,{167,217,232,23},list,function(_,entry)
                plan.extraActions=entry.value
                refresh(self,b)
            end)
            c.recent.selIndex=math.min(#list,(plan.extraActions or 0)+1)
            c.recent.enabled=#list>1
            c.recentNote=label(20,253,"^8"..L("只改变侍从的多技能加成。其他攻击的伤害和耗时不计入。","Changes the Squire bonus only. No extra damage or time."),14)
        else
            edit(battleFields)
        end
        c.rage.enabled=Damage.rageAvailable(x,self.gear)
        c.rage.tooltipText=L("填侍从自己的平均怒气（0 至 30）。需命中得怒或怒气辅助。仅怒气 III 未满怒时加攻速。","Squire stacks, 0–30. Requires Rage on hit or Rage support. Only Rage III adds speed below maximum.")
        c.syncCombat=new("CheckBoxControl"):CheckBoxControl(tl,{264,289,19},L("同步战斗配置","Sync configuration"),function(on)
            Live.sync(plan,on)
            redraw(2)
        end,nil,x.syncCombat)
        c.syncCombat.labelRight=true
        c.syncCombat.enabled=plan.combat~=nil
        c.syncCombat.tooltipText=L("读取配置页的敌人状态、抗性、固定物理减伤和召唤物猛攻。取消后恢复手填值。","Use target settings and minion Onslaught. Uncheck to restore manual values.")
        local help=L("灰色数值随配置更新。战旗范围与羁绊对象须手动确认。","Grey values follow Config. Confirm range and link target.")
        if x.fireRes~=nil then
            help=fmt(L("同步抗性   火 %g%%   冰 %g%%   雷 %g%%   /   范围与羁绊须确认","Synced res  Fire %g%%   Cold %g%%   Lightning %g%%"),x.fireRes,x.coldRes,x.lightRes)
        elseif not c.rage.enabled then
            help=L("灰色数值随配置更新。填写怒气需命中得怒或怒气辅助。","Config applies. Requires Rage on hit or Rage support.")
        end
        c.syncNote=label(20,435,function()
            if self.gear.noEleRes and x.enemyNear then
                return gold..L("胸甲生效，目标火、冰、雷抗按 0% 计算。上方保留原值。","Chest active. Fire, cold and lightning resists treated as 0%.")
            end
            return "^8"..(x.syncCombat and help or L("当前使用手动战斗条件。","Using manual conditions."))
        end,13)
        for i,row in ipairs(toggles) do
            local key=row[1]
            local xx,yy=20+((i-1)%3)*162,320+math.floor((i-1)/3)*28
            local cb=new("CheckBoxControl"):CheckBoxControl(tl,{xx,yy,19},L(row[2],row[3]),function(on)
                x[key]=on refresh(self,b)
            end,nil,x[key])
            cb.labelRight=true
            cb.enabled=not Live.locked(plan,key) and Live.available(plan,key)
            c[key]=cb
        end
        c.isolated.enabled=function() return x.siege and not Live.locked(plan,"isolated") end
        c.enemyNear.shown=self.gear.noEleRes
        c.enemyNear.tooltipText=L("敌人在侍从的在场范围内时，胸甲令其元素抗性为零，混沌抗性不变。与骑士范围分开判断。","The Squire's chest sets nearby enemies' elemental resistances to zero. Chaos is unaffected.")
        c.near.tooltipText=L("仅控制骑士施加给附近侍从的加成。","Applies the Knight's presence bonuses to the Squire.")
        c.banner.tooltipText=L("同步时需启用战旗并在配置中插旗。勾选表示侍从在旗帜范围内。","Enable and plant the banner in Config, then confirm Squire is in range.")
        c.link.tooltipText=L("同步时需启用圣焰羁绊。只在羁绊对象是侍从时勾选。","Requires the link skill when synced. Check only if the Squire is linked.")
        c.isolated.tooltipText=L("目标周围 6 米内没有其他同阵营单位。围城只在孤立时生效。","Vorana requires no other allies of the target within 6 metres.")
        c.uptime.tooltipText=L("0 至 100。按贴身攻击时间估算，扣除走位、追击和停顿。","0-100. Discount travel, repositioning and AI downtime.")
        if native then
            c.levels.state=true
            c.levels.enabled=false
            c.levels.tooltipText=L("腐化等级与装备加级由原版计算。","Native gear and corruption levels.")
        end
        if general then
            c.bell.shown=false
        else
            c.spins.tooltipText=L("填写 1 至 20 次。终局期间无法积累连击，按落钟消耗和有效命中自动补足整轮。","Up to 20. Adds spins if the bell needs more combo.")
            c.hits.tooltipText=L("一次完整旋风击命中同一目标的次数，1 至 30。打钟不产生连击。","1-30 hits on the enemy per full use. Hitting the bell grants no combo.")
            if not native then c.levels.tooltipText=L("仅用于攻略示例。","Guide example only.") end
            c.waves.tooltipText=L("每轮一口钟，0 至 10 次。按钟已受击次数估计品质加成。","0-10 hits on one bell. Quality uses preceding hits.")
        end
    elseif page==3 then
        c.help=label(20,65,gold..L("骑士联动时按差值保留手动修正。","Base excludes per-life and proximity bonuses."),15)
        edit(ownerFields)
        c.gemStr.tooltipText=L("自动统计同组启用的宝石。纯力量每颗 50，双属性含力量每颗 25，无需重复填写。","Enabled socketed gems are counted automatically. Pure STR gives 50, mixed STR gives 25.")
        c.ownerNote=label(20,419,"^8"..L("战旗按攻击总增和攻速提高等值估算。","Banner assumes equal more damage and increased speed."),14)
        c.owner.tooltipText=plan.notes and ZhCN.active and table.concat(plan.notes,"\n") or c.owner.tooltipText
    else
        self:details(c)
    end
    self:summary(c,stat,invalid)
    self.popup=self.manager:popup(self.id,852,536,title,c,nil,nil,"close")
end

function P:slots(b,c,redraw)
    local plan,items,tab=self.plan,self.items,b.itemsTab
    local source=plan.gearSource=="kept" and L("沿用旧配装","Retained gear")
        or plan.gearSource=="import" and L("随角色导入","Imported gear")
        or plan.gearSource=="paste" and L("已粘贴装备","Pasted gear")
        or next(items) and L("当前配装","Current gear") or L("未装备","No gear")
    c.help=label(20,66,gold..source..L("   /   悬停物品可比较替换收益。","   /   Hover to compare."),15)
    -- Borrow the native tooltip, suppressing comparisons to Knight slots.
    local view=setmetatable({showStatDifferences=false},{__index=tab})
    for i,slot in ipairs(Plan.slots) do
        local y=96+(i-1)*46
        local locked=i==2 and items["Weapon 1"] and not items["Weapon 1"].base.tags.onehand
        local missing=plan.refs[slot]~=0 and not items[slot]
        c["name"..i]=label(20,y+5,"^7"..L(names[i],short[i])..(missing and "^1*" or ""))
        local list={{id=0,label=locked and L("双手武器占用","Two-handed") or L("空","Empty")}}
        local selected=1
        local function add(id,item,name)
            if not Plan.accept(item,slot,items["Weapon 1"]) or (i==2 and item==items["Weapon 1"]) then return end
            list[#list+1]={id=id,item=item,label=name or ("#"..id.."  "..itemLabel(item))}
            if items[slot]==item then selected=#list end
        end
        if not locked then
            local sample=Plan.sample(slot)
            if sample then add(-1,sample,gold..L("示例  ","Guide  ")..L(sampleNames[i],itemLabel(sample))) end
            for _,id in ipairs(tab.itemOrderList) do add(id,tab.items[id]) end
        end
        local select=new("DropDownControl"):DropDownControl(tl,{80,y,309,26},list,function(_,entry)
            plan.gearSource="manual"
            Plan.pick(plan,slot,entry.id,entry.item)
            redraw()
        end)
        select.selIndex=selected
        select.enabled=not locked
        select.enableDroppedWidth=true
        select.maxDroppedWidth=430
        select.tooltipFunc=function(tip,mode,_,entry)
            tip:Clear()
            if not entry or mode=="OUT" then return end
            if entry.item then view:AddItemTooltip(tip,entry.item,tab.slots[slot],nil,432) end
            if mode=="HOVER" then
                local proposed=copyTable(items,true)
                proposed[slot]=entry.item
                if i==1 and entry.item and not entry.item.base.tags.onehand then proposed["Weapon 2"]=nil end
                local r,_,why=Plan.evaluate(plan,proposed)
                tip:AddSeparator(14)
                if not r then
                    tip:AddLine(16,amber..(why or L("请检查技能和武器。","Check skill and weapon.")))
                elseif self.result then
                    local diff=r.total-self.result.total
                    tip:AddLine(16,(diff>=0 and mint or amber)..L("侍从秒伤变化  ","Squire DPS change  ")..fmt("%+.0f",diff))
                else
                    tip:AddLine(16,mint..L("侍从秒伤  ","Squire DPS  ")..num(r.total))
                end
            end
        end
        c["slot"..i]=select
        local copy=btn(397,y,87,L("加到列表","Add copy"),function()
            local result=Equipment.add(b,items[slot])
            if not result then return redraw(1,L("此物品无法复制。","Copy failed.")) end
            plan.gearSource="manual"
            Plan.pick(plan,slot,result.id,result)
            self.reveal=result.id
            redraw(1,L("已选中物品列表里的副本，可在原版编辑区调整。","Selected the copy. Edit it on the Items tab."))
        end)
        copy.tooltipText=L("复制到本流派的物品列表并供侍从试穿。不会自动装备给骑士。","Add a native item for editing. Never auto-equip on the Knight.")
        copy.enabled=items[slot]~=nil and not tab.displayItem
        if tab.displayItem then copy.tooltipText=L("请先完成物品编辑。","Finish editing the open item first.") end
        c["copy"..i]=copy
    end
    c.pasteGear=btn(20,380,135,L("粘贴侍从装备","Paste gear"),function()
        local n,reason=PasteGear.add(plan,tab,Paste())
        if not n then
            local err=reason=="offhand" and L("双手武器不能搭配副手。","Cannot use an off-hand with a two-handed weapon.")
                or L("请复制以 Rarity 开头的英文物品文本。每个部位最多一件。","Copy English item text starting with Rarity, one item per slot.")
            return self.app:OpenMessagePopup(title(),err)
        end
        redraw(1,fmt(L("已选中 %d 件物品。点击「应用到此流派」保存侍从配装，骑士装备不变。","Selected %d items. Apply to save the loadout. Knight gear unchanged."),n))
    end)
    c.pasteGear.enabled=not tab.displayItem
    c.pasteGear.tooltipText=L("在 poe.ninja 的 Squire 区复制英文物品。可一次粘贴多件，每件以 Rarity 开头。加入列表并移除试穿中的示例。","Copy PoB items from Squire. Paste one or more Rarity blocks. Adds to Items and clears samples.")
    c.clear=btn(165,380,106,L("卸下全部","Unequip all"),function()
        plan.gearSource="manual"
        for _,slot in ipairs(Plan.slots) do Plan.pick(plan,slot,0) end
        redraw()
    end)
    c.explain=label(282,385,"^8"..L("金色为示例，编号为流派物品。","Gold = sample. # = item."),13)
    if not plan.skills or #plan.skills==0 then
        c.advice=label(20,421,"^8"..L("在召唤侍从组中添加攻击宝石，或在战斗条件中手动试算旋风击。","Socket an attack in Summon Squire, or try Assault in Combat."),14)
        return
    end
    local auto=Plan.action(plan,items)
    local list={{label=L("自动","Auto")..(auto and not plan.action and " · "..tr(auto.name) or "")}}
    local sel=1
    for _,entry in ipairs(plan.skills) do
        local ok=Skills.fits(entry,items)
        local suffix=entry.id=="WhirlingAssaultPlayer" and plan.x.bell and L(" + 风雷钟"," + Bell") or ""
        list[#list+1]={label=(ok and "" or amber)..tr(entry.name)..suffix,id=entry.id}
        if entry.id==plan.action then sel=#list end
    end
    if plan.action and sel==1 then
        list[#list+1]={label=amber..L("原技能未启用","Unavailable"),id=plan.action}
        sel=#list
    end
    c.actionLabel=label(20,421,L("主攻","Attack"))
    c.action=new("DropDownControl"):DropDownControl(tl,{80,416,228,26},list,function(_,entry)
        plan.action,plan.part,plan.extraActions=entry.id,nil,0
        redraw()
    end)
    c.action.selIndex=sel
    c.action.enableDroppedWidth=true
    c.action.tooltipText=L("自动跟随主技能。选择指定宝石后固定试算，橙色表示不满足条件。","Auto follows the main skill. Select to pin an attack. Orange indicates a restriction.")
    if auto then
        local parts={}
        for i,part in ipairs(auto.grantedEffect.statSets) do
            parts[i]={value=i,label=Skills.partName(part.label or auto.name)}
        end
        c.part=new("DropDownControl"):DropDownControl(tl,{316,416,168,26},parts,function(_,entry)
            plan.action,plan.part=auto.id,entry.value
            redraw()
        end)
        c.part.selIndex=math.min(#parts,plan.part or self.result and self.result.part or 1)
        c.part.enabled=#parts>1 and auto.id~="TempestBellPlayer"
        c.part.enableDroppedWidth=true
        c.part.tooltipText=L("切换原版技能段时会固定此技能。不同段不直接相加。","Selecting a part pins the attack. Other parts are not added.")
    end
end

function P:summary(c,stat,invalid)
    c.total=label(512,68,function()
        if next(invalid) then return amber..L("请检查输入","Check inputs") end
        if self.reason then return amber..L("暂无法估算","No estimate") end
        if not self.plan.build and not Damage.weaponFits(self.gear.weaponType) then return amber..L("需要装备近战长杖","Equip a quarterstaff") end
        if not self.result then return amber..L("请核对技能等级和攻速","Check levels and speed") end
        return mint..num(self.result.total)..L("  秒伤","  DPS")
    end,25)
    stat("delta",103,function(r)
        if not self.baseline or self.baseline<=0 then return "^8"..L("尚无对比基准","No baseline") end
        local pct=100*(r.total/self.baseline-1)
        return "^8"..L("基准  ","Base  ")..num(self.baseline).."    "..(pct<0 and amber or mint)..fmt("%+.1f%%",pct)
    end)
    stat("attributes",122,function(r)
        return fmt(L("侍从    力量 %d    敏捷 %d    智慧 %d","Squire    STR %d    DEX %d    INT %d"),r.str,r.dex,r.int)
    end,14)
    if self.plan.build and not self.result then
        c.why=label(512,138,amber..(self.reason or L("检查技能和武器","Check gear and skills")),14)
        c.next=label(512,188,"^8"..L("在技能页确认宝石已放入召唤侍从。","Check your Summon Squire sockets."),14)
        c.more=label(512,214,"^8"..L("在左下角选择匹配的攻击和技能段。","Select an attack and part below."),14)
        return
    end
    if self.result and self.result.hitDPS then
        stat("damage",151,function(r) return gold..tr(r.name)..fmt(L("   %d 级  /  单项","   Lv %d  /  one action"),r.level) end)
        stat("partName",177,function(r) return Skills.partName(r.partName or r.name) end)
        stat("dps1",209,function(r) return L("击中秒伤     ","Hit DPS     ")..num(r.hitDPS) end)
        stat("dps2",235,function(r) return L("持续秒伤     ","DoT DPS     ")..num(r.dotDPS) end)
        stat("avg",269,function(r) return L("单次动作均伤    ","Average per use    ")..num(r.burst) end)
        stat("time",295,function(r) return fmt(L("动作间隔 %.3f 秒   /   输出 %d%%","%.3fs per use   /   uptime %d%%"),r.time,self.plan.x.uptime) end)
        stat("critical",321,function(r) return fmt(L("暴击率 %.2f%%    暴击倍率 %.2f","Crit %.2f%%   Multiplier %.2f"),r.crit,1+r.bonus/100) end)
        stat("used",347,function(r) return fmt(L("近 8 秒使用 %d 种技能    怒气 %d","%d recent skills   Rage %d"),r.used,r.rage) end)
        local warning=L("单项估算，未合并其他技能或触发。","One action. No other skills or triggers.")
        if data.skills[self.result.id].skillTypes[SkillType.CreatesShades] then
            warning=L("仅计当前段，未合并暗影追击伤害。","Shade follow-up attacks excluded.")
        elseif self.result.id=="SunderPlayer" and self.result.part==2 then
            warning=L("冲击波需其他敌人触发，单体看主波。","Shockwaves need other enemies.")
        end
        c.caveat=label(512,391,amber..warning,14)
        c.scope=label(512,418,"^8"..L("在计算明细中核对辅助和估算范围。","See Details for supports and coverage."),14)
        return
    end
    c.damage=label(512,145,gold..L("单体击中  /  每秒贡献","Hits  /  DPS contribution"))
    local fields={{"whirlDPS","旋风击","Whirling Assault"},{"impactDPS","落钟冲击","Impact"},{"waveDPS","风雷钟震波","Shockwaves"}}
    for i,row in ipairs(fields) do
        local y=144+29*i
        c["skill"..i]=label(512,y,"^7"..L(row[2],row[3]))
        stat("dps"..i,y,function(r) return "^7"..num(r[row[1]]) end)
        c["dps"..i].x=687
    end
    stat("effects",254,function(r)
        local lock=r.finality>0 and fmt(L("终局禁连击 %.1f 秒","Finality %.1fs"),r.finality) or ""
        local rage=r.canGainRage and fmt(L("   怒气 %d / %d 层","   Rage %d/%d"),r.rage,r.maxRage) or ""
        return "^8"..lock..rage
    end,14)
    stat("cycle",277,function(r) return gold..fmt(L("每轮 %.2f 秒   /   输出时间 %d%%","%.2fs cycle   /   %d%% uptime"),r.time,self.plan.x.uptime) end)
    stat("summaryHits",309,function(r)
        return fmt(L("旋风击 %d 次   命中 %d 次","%d spins   %d enemy hits"),r.spins,r.spins*self.plan.x.hits)
    end)
    stat("summaryWaves",336,function(r)
        return self.plan.x.bell and fmt(L("落钟 1 次    震波 %d 次    上限 %d","1 bell   %d waves   cap %d"),r.waves,r.cap) or L("不使用风雷钟","No bell")
    end)
    stat("critical",363,function(r)
        return fmt(L("暴击率 %.2f%%    暴击倍率 %.2f","Crit %.2f%%   Multiplier %.2f"),r.crit,1+r.bonus/100)
    end)
    stat("lvl",390,function(r)
        if not self.plan.x.bell then return fmt(L("旋风击 %d 级","Assault Lv %d"),r.wl) end
        return fmt(L("旋风击 %d 级    风雷钟 %d 级","Assault Lv %d    Bell Lv %d"),r.wl,r.bl)
    end)
    c.caveat=label(512,421,"^8"..L("一名侍从的估算，不含分身和清怪溢伤。","Estimate. No clones or overkill."),14)
end

function P:details(c)
    local r,g,x=self.result,self.gear,self.plan.x
    if not r then
        c.help=label(20,80,amber..L("请检查侍从主手与战斗条件。","Check weapon and combat settings."))
        return
    end
    if r.id then
        local active={}
        for _,id in ipairs(r.supports) do active[id]=true end
        local rows={
            gold..tr(r.name)..fmt(L("   %d 级  /  %s","   Lv %d  /  %s"),r.level,Skills.partName(r.partName or r.name)),
            fmt(L("力量 %d    敏捷 %d    智慧 %d    符文 %d 枚","STR %d   DEX %d   INT %d   Runes %d"),r.str,r.dex,r.int,g.runes),
            fmt(L("额外随机元素 +%g%%    羁绊火焰均值 %.1f","Extra random element +%g%%   Link fire %.1f"),r.runeGain,r.link),
            r.rotation and fmt(L("旋风击 %s    落钟 %s    震波 %s","Assault %s   Impact %s   Wave %s"),num(r.whirl),num(r.impact),num(r.wave))
                or fmt(L("平均每击 %s    每次动作 %g 击    间隔 %.3f 秒","Hit %s    Hits per use %g    Time %.3fs"),num(r.avg),r.hits,r.time),
            gold..L("主攻辅助与召唤加成","Attack supports and summoning bonuses"),
        }
        for _,s in ipairs(self.plan.supports) do
            local applies=active[s.id]
            local summon=s.id=="SupportFeedingFrenzyPlayerTwo" and x.feeding
            local ok=Skills.proxyAllows(s,Plan.action(self.plan,self.items))
            local state=summon and mint..L("召唤加成","Summon") or applies and mint..L("原版已接入","Native support")
                or not ok and amber..L("限制侍从使用","Proxy excluded") or "^8"..L("未用于该动作","Not applied")
            rows[#rows+1]=tr(s.name).."    "..state
        end
        if #self.plan.supports==0 then rows[#rows+1]="^8"..L("未插入辅助宝石。","No socketed supports.") end
        rows[#rows+1]=gold..L("估算范围","Coverage")
        rows[#rows+1]=r.rotation and fmt(L("旋风击 %.3f 秒   落钟 %.3f 秒   终局 %.2f 秒","Assault %.3fs   Bell %.3fs   Finality %.2fs"),r.turn,r.drop,r.finality)
            or L("只算当前段，假设满足施放条件。未推断侍从的技能顺序。","One part, assuming usable. No AI rotation assumed.")
        rows[#rows+1]="^8"..(r.rotation and L("只计直接击中。震波次数按连击、间隔和持续时间限制。","Direct hits only. Waves limited by combo and time.")
            or L("持续伤害取原版值。未合并其他段、分身和装备触发技能。","Native DoT. Other parts, clones and triggers excluded."))
        rows[#rows+1]="^8"..L("宝石腐化和装备加级由原版处理。条件效果按配置估算。","Native gem and gear levels. Conditional effects use Config.")
        for i,s in ipairs(rows) do c["detail"..i]=label(20,40+i*29,s,15) end
        return
    end
    local rows={
        gold..L("属性与装备","Stats and equipment"),
        fmt(L("力量 %d    钢铁意志转攻击 +%d%%    暴伤加成 %.1f%%","STR %d    Iron Will to attacks +%d%%   Crit bonus %.1f%%"),r.str,r.iron,r.bonus),
        fmt(L("生命 %d    每百血 %d 档    通用增伤 %.1f%%","Life %d    %d steps    Increased damage %.1f%%"),x.life,r.steps,r.inc),
        fmt(L("攻击点伤均值 %.2f    其中羁绊火焰 %.2f","Base hit %.2f    Fire from link %.2f"),r.base,r.link),
        fmt(L("武器攻速 %.2f    攻速提高 %.1f%%    元素提高 %.1f%%","Weapon APS %.2f    Speed +%.1f%%    Elemental +%.1f%%"),g.aps,r.speed,g.ele),
        fmt(L("近 8 秒技能 %d 种    伤害总增合计 x %.3f","%d skills in 8 s    Combined more x %.3f"),r.used,r.more),
        gold..L("期望单击  /  已含暴击和目标减伤","Average hits including crits and mitigation"),
        fmt(L("旋风击 %s    冲击 %s    震波 %s","Assault %s   Impact %s   Wave %s"),num(r.whirl),num(r.impact),num(r.wave)),
        fmt(L("每次旋风击 %.3f 秒    每次落钟 %.3f 秒","Assault %.3f s    Bell %.3f s"),r.turn,r.drop),
        r.finality>0 and fmt(L("终局 %.2f 秒，与落钟动作重叠。禁连击期间仍计伤害。","Finality %.2fs overlaps bell placement. Hits still deal damage."),r.finality)
            or "^8"..L("连击不足自动增加旋风击次数。假设落钟命中目标。","Adds full spins for combo. Assumes the impact hits."),
        "^8"..L("只计一口钟。按有效震波前已受击次数估算品质。","One bell. Quality uses previous hits."),
        "^8"..L("未计触发词缀、异常持续伤害及其他伙伴的伤害。","No triggered mods, damage over time or other allies."),
        "^8"..L("启用的同组宝石自动贡献属性，腐化等级只计一次。","Gem attributes and corruptions are included once."),
    }
    if next(r.scaled) or g.noEleRes or r.runeGain>0 then
        rows[1]=gold..fmt(L("侍从    力量 %d    敏捷 %d    智慧 %d","Squire    STR %d    DEX %d    INT %d"),r.str,r.dex,r.int)
        rows[2]=fmt(L("按属性加成    伤害 +%g%%    攻速 +%g%%    闪电均值 +%g","From stats    Damage +%g%%    Speed +%g%%    Lightning +%g"),r.scaled.inc or 0,r.scaled.speed or 0,r.scaled.light or 0)
        rows[3]=fmt(L("增伤合计 %g%%    符文 %d 枚    按符文额外元素 +%g%%","Damage +%g%%    %d runes    Random gain +%g%%"),r.inc,g.runes,r.runeGain)
        rows[11]=r.noEleRes and gold..L("目标在侍从范围内，胸甲令火、冰、雷抗归零。","Chest sets nearby targets' elemental resists to 0%.")
            or "^8"..L("沿用战斗条件中的目标抗性。","Using the configured target resistances.")
        rows[12]=fmt(L("宝石提供    力量 +%g    敏捷 +%g    智慧 +%g","Gems    STR +%g    DEX +%g    INT +%g"),x.gemStr,x.gemDex,x.gemInt)
        rows[13]=fmt(L("怒气 III 攻速 +%g%%    当前怒气 %d / %d    不计分身","Rage III speed +%g%%    Rage %d/%d    No clones"),r.rageSpeed,r.rage,r.maxRage)
    end
    for i,s in ipairs(rows) do c["detail"..i]=label(20,40+i*29,s,15) end
end
return P
