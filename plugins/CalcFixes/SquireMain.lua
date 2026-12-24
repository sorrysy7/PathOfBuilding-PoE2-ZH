local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local Damage=LoadModule("Adapter/CalcFixes/SquireDamage")
local Owner=LoadModule("Adapter/CalcFixes/SquireOwner")
local Live=LoadModule("Adapter/CalcFixes/SquireLive")
local Equipment=LoadModule("Adapter/GearAdvisor/Equipment")
local P={id="squire-dps"}
local function L(zh,en) return ZhCN.active and zh or en end
local function title() return L("骑士   /   侍从装备与伤害","Knight   /   Squire gear and damage") end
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
    {"hits","每次对敌命中数","Hits per spin"},{"spins","每轮旋风击次数","Spins / cycle"},
    {"waves","每钟有效震波数","Waves / bell"},{"quality","钟品质 %","Bell quality %"},
    {"uptime","输出时间占比 %","Uptime %"},{"ailments","钟上异常种数","Bell ailments"},
    {"weakness","暴击弱点层数","Crit weakness"},{"haste","额外攻速 %","Extra speed %"},
    {"res","有效元素抗性 %","Element res %"},{"chaosRes","有效混沌抗性 %","Chaos res %"},
    {"reduction","物理减伤 %","Phys reduction %"},{"shock","感电承伤 %","Shock taken %"},
}
local toggles={
    {"near","在场范围内","In presence"},{"link","圣焰羁绊","Fire link"},{"bell","使用风雷钟","Use bell"},
    {"feeding","狂噬 II","Feeding II"},{"giant","巨型化","Gigantic"},{"siege","沃拉娜的围城","Vorana"},
    {"isolated","目标孤立","Isolated"},{"banner","战旗范围内","Banner"},{"intimidate","威吓","Intimidated"},
    {"onslaught","猛攻","Onslaught"},{"levels","计入装备技能等级（待验证）","Count gear levels (uncertain)"},
}

local function refresh(self,b)
    local items,missing=Plan.items(self.plan,b.itemsTab)
    self.items,self.missing=items,missing
    self.result,self.gear=Plan.evaluate(self.plan,items)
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
    self.plan=saved or Plan.example()
    if o.selected or (o.found and self.plan.source=="owner") then
        Live.bind(self.plan,o,not saved)
    end
    refresh(self,b)
    self.baseline=self.baseline or (self.result and self.result.total)
    if self.plan.x.whirlLv<1 then
        self:show(b,2,L("未读到旋风击，请在同组加入宝石，或手填实际等级。","Add Assault in this group or enter its level."))
    else self:show(b,1) end
end

function P:show(b,page,message)
    local plan,tab=self.plan,b.itemsTab
    local x=plan.x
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
            local xx,yy=20+((i-1)%2)*244,92+math.floor((i-1)/2)*32
            c[key.."Label"]=label(xx,yy+3,L(row[2],row[3]),15)
            c[key]=new("EditControl"):EditControl(tl,{xx+148,yy,76,22},tostring(x[key]),nil,"^%d%.%-",8,function(text)
                local n=Plan.number(key,text)
                invalid[key]=not n or nil
                if n then x[key]=n refresh(self,b) end
            end)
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
        if not o.whirlLv then
            o.whirlLv=0
            message=L("未读到旋风击，请先在战斗条件填写等级。","Enter the missing Assault level in Combat.")
        end
        Live.bind(plan,o,true)
        plan.x.near=false
        if o.whirlLv==0 then redraw(2,message)
        else redraw(3,L("请核对加成，战斗增益需重新勾选。","Check the values and enable combat buffs.")) end
    end)
    c.owner.tooltipText=L("保留侍从装备，重置手动修正和战斗条件。应用后骑士加成自动更新。","Refresh bonuses and conditions. Keeps Squire gear.")
    c.reset=btn(153,492,115,L("攻略示例","Example"),function()
        self.plan=Plan.example()
        redraw(1)
    end)
    c.reset.tooltipText=L("重置预览中的装备、加成与条件。","Reset this preview to the example.")
    c.pin=btn(276,492,107,L("设为基准","Set baseline"),function()
        self.baseline=self.result.total
    end)
    c.pin.enabled=function() return self.result~=nil and not next(invalid) end
    c.apply=btn(582,492,148,L("应用到此流派","Apply to build"),function()
        Live.capture(plan)
        Plan.save(b,plan)
        redraw(page,L("已应用。选择侍从主技能查看左栏和装备顾问，保存流派以保留方案。","Applied. Save your build to keep the plan."))
    end)
    local guideOnly=plan.source=="guide" and b.calcsTab.mainOutput.SquireActive
    c.apply.enabled=function() return not guideOnly and not next(invalid) and not self.missing and self.result~=nil end
    c.apply.tooltipText=L("选择侍从主技能后，左栏、天赋和装备顾问跟随本方案。骑士装备不变。","Select Squire for sidebar, tree and advisor estimates. Keeps Knight gear.")
    c.close=btn(738,492,94,L("关闭","Close"),close)
    c.notice=label(20,461,function()
        if next(invalid) then return amber..L("请输入有效数值，次数和等级需为整数。","Check inputs. Levels and hit counts must be integers.") end
        if self.missing then return amber..L("列表中的物品已移除或更换了底材。请重新选择带 * 的部位。","Missing or replaced items. Re-select slots marked *.") end
        if guideOnly then return amber..L("正在查看攻略示例。先点「读取当前骑士」再应用。","Guide only. Read Knight before applying.") end
        return message and mint..message or "^8"..L("点击「应用到此流派」联动左栏、天赋和装备顾问。关闭放弃未应用的改动。","Apply to update the sidebar, tree and advisor. Close discards pending changes.")
    end,15)
    if page==1 then
        self:slots(b,c,redraw)
    elseif page==2 then
        c.help=label(20,65,gold..L("按单个目标填写，震波数会按触发间隔限制。","Single target. Bell cooldown limits waves."),15)
        edit(battleFields)
        for i,row in ipairs(toggles) do
            local key=row[1]
            local xx,yy=20+((i-1)%3)*162,320+math.floor((i-1)/3)*28
            local cb=new("CheckBoxControl"):CheckBoxControl(tl,{xx,yy,19},L(row[2],row[3]),function(on)
                x[key]=on refresh(self,b)
            end,nil,x[key])
            cb.labelRight=true
            c[key]=cb
        end
        c.isolated.enabled=function() return x.siege end
        c.isolated.tooltipText=L("目标周围 6 米内没有其他同阵营单位。围城只在孤立时生效。","Vorana requires no other allies of the target within 6 metres.")
        c.uptime.tooltipText=L("0 至 100。按贴身攻击时间估算，扣除走位、追击和停顿。","0-100. Discount travel, repositioning and AI downtime.")
        c.spins.tooltipText=L("一轮最多 20 次。连击不足时按命中敌人 4 次的要求自动补足。","Up to 20. Adds spins if the bell needs more combo.")
        c.hits.tooltipText=L("一次完整旋风击命中同一目标的次数，1 至 30。打钟不产生连击。","1-30 hits on the enemy per full use. Hitting the bell grants no combo.")
        c.levels.tooltipText=L("按技能标签推算，长杖的打击等级只加给旋风击。","By tags. Strike levels affect Whirling Assault alone.")
        c.waves.tooltipText=L("每轮一口钟，0 至 10 次。按钟已受击次数估计品质加成。","0-10 hits on one bell. Quality uses preceding hits.")
    elseif page==3 then
        c.help=label(20,65,gold..L("骑士联动时按差值保留手动修正。","Base excludes per-life and proximity bonuses."),15)
        edit(ownerFields)
        c.gemStr.tooltipText=L("示例未计辅助的力量贡献。若确认单力量辅助生效，可填 50。","Example excludes support requirements. Enter 50 if a pure STR support counts.")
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
    c.help=label(20,66,gold..L("选择物品列表中的装备，悬停比较替换收益。","Select inventory items. Hover to compare."),15)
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
                local r=Plan.evaluate(plan,proposed)
                tip:AddSeparator(14)
                if not r then
                    tip:AddLine(16,amber..L("这两项技能需要长杖。","Quarterstaff required."))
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
            Plan.pick(plan,slot,result.id,result)
            self.reveal=result.id
            redraw(1,L("已选中物品列表里的副本，可在原版编辑区调整。","Selected the copy. Edit it on the Items tab."))
        end)
        copy.tooltipText=L("复制到本流派的物品列表并供侍从试穿。不会自动装备给骑士。","Add a native item for editing. Never auto-equip on the Knight.")
        copy.enabled=items[slot]~=nil and not tab.displayItem
        if tab.displayItem then copy.tooltipText=L("请先完成物品编辑。","Finish editing the open item first.") end
        c["copy"..i]=copy
    end
    c.clear=btn(20,380,110,L("卸下全部","Unequip all"),function()
        for _,slot in ipairs(Plan.slots) do Plan.pick(plan,slot,0) end
        redraw()
    end)
    c.explain=label(142,385,"^8"..L("金色为截图复原，编号为本流派物品。","Gold = example. # = build item."),15)
    c.advice=label(20,421,"^8"..L("旋风击与风雷钟需要近战长杖。请先在原版物品页创建新装备。","Create items on Items first. Both skills require a quarterstaff."),14)
end

function P:summary(c,stat,invalid)
    c.total=label(512,68,function()
        if next(invalid) then return amber..L("请检查输入","Check inputs") end
        if not Damage.weaponFits(self.gear.weaponType) then return amber..L("需要装备近战长杖","Equip a quarterstaff") end
        if not self.result then return amber..L("请核对技能等级和攻速","Check levels and speed") end
        return mint..num(self.result.total)..L("  秒伤","  DPS")
    end,25)
    stat("delta",103,function(r)
        if not self.baseline or self.baseline<=0 then return "^8"..L("尚无对比基准","No baseline") end
        local pct=100*(r.total/self.baseline-1)
        return "^8"..L("基准  ","Base  ")..num(self.baseline).."    "..(pct<0 and amber or mint)..fmt("%+.1f%%",pct)
    end)
    c.damage=label(512,142,gold..L("单体击中  /  每秒贡献","Hits  /  DPS contribution"))
    local fields={{"whirlDPS","旋风击","Whirling Assault"},{"impactDPS","落钟冲击","Impact"},{"waveDPS","风雷钟震波","Shockwaves"}}
    for i,row in ipairs(fields) do
        local y=144+29*i
        c["skill"..i]=label(512,y,"^7"..L(row[2],row[3]))
        stat("dps"..i,y,function(r) return "^7"..num(r[row[1]]) end)
        c["dps"..i].x=687
    end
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
        "^8"..L("连击不足自动增加旋风击次数。假设落钟命中目标。","Adds full spins for combo. Assumes the impact hits."),
        "^8"..L("只计一口钟。按有效震波前已受击次数估算品质。","One bell. Quality uses previous hits."),
        "^8"..L("未计触发词缀、异常持续伤害及其他伙伴的伤害。","No triggered mods, damage over time or other allies."),
        "^8"..L("装备等级和辅助宝石的额外力量请按实测调整。","Check gear levels and extra STR from supports."),
    }
    for i,s in ipairs(rows) do c["detail"..i]=label(20,40+i*29,s,15) end
end
return P
