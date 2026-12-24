-- F9 starts with the current gear. The old budget planner remains a separate
-- dialog. Results and pending calculations are private to this open build.
local Engine=LoadModule("Adapter/GearAdvisor/Engine")
local Report=LoadModule("Adapter/GearAdvisor/Report")
local Card=LoadModule("Adapter/GearAdvisor/ItemCard")
local View={}
View.__index=View
local id="gear-advisor"
local gold,dim,good,warm,white,blue="^xE5C484","^xABB4C2","^x80DDB5","^xFFA477","^7","^xAACDFF"
local left={"TOPLEFT",nil,"TOPLEFT"}
local function L(zh,en) return ZhCN.active and zh or en end
local function clean(s)
    return (tostring(s or ""):gsub("%^x%x%x%x%x%x%x",""):gsub("%^%d",""):gsub("[%c^]"," "))
end
local function tr(s)
    local v=clean(s)
    return ZhCN.active and ZhCN.translate(v) or v
end
local function fit(s,width,h)
    s=tr(s)
    if DrawStringWidth(h,"VAR",s)<=width then return s end
    local out,size={},DrawStringWidth(h,"VAR","...")
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        size=size+DrawStringWidth(h,"VAR",ch)
        if size>width then break end
        out[#out+1]=ch
    end
    return table.concat(out).."..."
end
local function pct(n)
    return n and ("%+.1f%%"):format(n) or "--"
end
local function delta(n)
    return (not n and dim or n>0 and good or n<0 and warm or dim)..pct(n)
end
local function rating(n)
    return n and ("%.1f"):format(n) or "--"
end
local function title(item)
    if not item then return L("空栏位","Empty slot") end
    return tr(item.title or item.name or item.baseName or item.type)
end
local function warning(row)
    return row.warnings and #row.warnings>0 and table.concat(row.warnings," / ") or row.blocked
end
local function pair(row)
    return "DPS "..delta(row.dps)..dim.."     "..L("有效生命 ","EHP ")..delta(row.ehp)
end
local function heading(col,j,squire)
    if squire and j==3 then return L("侍从 DPS","Squire DPS") end
    if squire and j==4 then return L("骑士生存","Knight EHP") end
    return L(col[2],col[3])
end
local function choice(s)
    if s.best then return s.best end
    local a,b=s.topDamage,s.topDefence
    if a and (not b or a.dps>=b.ehp) then return a end
    return b
end
local function label(x,y,h,text)
    return new("LabelControl"):LabelControl(left,{x,y,0,h},text)
end
local function bar(x,y,width,height,ratio,color)
    local ctl=new("Control"):Control(left,{x,y,width,height})
    function ctl:Draw()
        local a,b=self:GetPos()
        local n=math.max(0,math.min(1,ratio() or 0))
        SetDrawColor(.22,.24,.26)
        DrawImage(nil,a,b,width,height)
        if n>0 then
            SetDrawColor(unpack(color or {.87,.70,.42}))
            DrawImage(nil,a,b,math.floor(n*width+.5),height)
        end
        SetDrawColor(1,1,1)
    end
    return ctl
end

function View.new(owner,build)
    return setmetatable({owner=owner,app=owner.app,itemsTab=build.itemsTab,report=Report.new(build),
        order="damage",goal="balanced",page=1},View)
end
function View:button(c,key,x,y,width,text,fn,tip,h)
    local b=self.owner:button(x,y,width,text,fn,h or 24)
    b.tooltipText=tip
    c[key]=b
    return b
end
function View:popup(w,h,name,c)
    if self.report.squire then name=name..L(" · 侍从预估伤害 / 骑士生存"," · Est. Squire DPS / Knight EHP") end
    return self.owner.manager:popup(id,w,h,name,c,nil,nil,"close")
end
function View:close()
    if self.app.popups[1]==self.dialog then self.app:ClosePopup() end
    self.dialog=nil
    if self.report.kind=="craft" then self.report.task=nil end
end
function View:show()
    if self.report:changed() or not (self.report.slots or self.report.task) then self.report:scan() end
    self.screen,self.page="home",1
    self:render()
end
function View:tick()
    if not self.dialog or self.app.popups[1]~=self.dialog then return end
    if self.report:changed() then return self:show() end
    if self.report:tick() then self:render() end
end
function View:select(index,screen)
    local slots=self.report.slots
    self.index=(index-1)%#slots+1
    self.page,self.screen=1,screen
    if screen=="craft" then
        self.report:craft(slots[self.index],self.goal,self.level)
    else
        self.report.task,self.report.error=nil,nil
    end
    self:render()
end
function View:help()
    local c={}
    local lines={
        L("分数越低，同部位的参考装备能带来的提升越大。","Lower scores indicate more room to upgrade within the reference pool."),
        L("比较原版可获取的传奇和稀有模板。没有可用参照时，补算同底材稀有装备。","Uses obtainable uniques and rare templates. A same-base rare fills missing slots."),
        self.report.squire and L("伤害分 = 侍从预估 DPS / 同槽最高侍从 DPS × 100，生存分使用骑士有效生命。",
            "Damage score uses estimated Squire DPS. Survival uses the Knight's EHP.") or
            L("伤害分 = 当前主技能 DPS / 同槽最高 DPS × 100，现装也参与比较。","Damage score = 100 × current skill DPS / highest slot DPS, including current gear."),
        L("生存分按有效生命同法计算。总分取可计算项目的平均值。","Survival uses effective hit pool (EHP). The score averages the available axes."),
        L("两项最高值可能来自不同装备。100 分仅说明这批参照没有更高数值。","Maxima may come from different items. 100 only refers to this item pool."),
        L("属性或抗性不足的方案仅表示潜力。冲突、主技能失效等不计分。","Potential includes stat or resistance gaps. Conflicts and invalid skills are excluded."),
        L("请在天赋树的任务奖励中核对属性和精魂，重新打开顾问后会自动重算。","Check quest rewards on the passive tree. Reopening after changes recalculates scores."),
        L("传奇特殊机制和手感可能没有体现在面板里，点装备名称查看词缀。","Open an item for its special effects. Some mechanics are not in the numbers."),
    }
    for i,line in ipairs(lines) do c[i]=label(21,29+(i-1)*30,16,(i==1 and gold or white)..fit(line,660,16)) end
    c.close=self.owner:button(241,282,214,L("返回","Back"),function() self.app:ClosePopup() end)
    self:popup(704,326,L("评分依据","Scoring"),c)
end
function View:inspect(slot,row)
    local c={}
    local w=self.width
    if row then
        c.stats=label(20,26,17,dim..L("换上后   ","Equipping    ")..pair(row))
        if self.report.squire and row.beforeDps and row.afterDps then
            c.stats.label=dim..L("侍从预估 DPS  %.0f → %.0f  ","Est. Squire DPS  %.0f → %.0f  "):format(row.beforeDps,row.afterDps)
                ..delta(row.dps)..dim..L("    骑士有效生命 ","    Knight EHP ")..delta(row.ehp)
        end
        local reason=warning(row)
        c.warn=label(20,51,16,reason and warm..fit(reason,w-40,16) or good..L("未发现换装限制","No detected conflicts"))
    else
        c.stats=label(20,26,17,L("伤害分  ","Damage  ")..rating(slot.damageScore)..L("     生存分  ","     Survival  ")..rating(slot.defenceScore)
            ..L("     同槽参照  ","     Comparisons  ")..slot.compared)
        c.warn=label(20,51,16,dim..L("取下这件装备的变化    ","Removing this item    ").."DPS "..delta(slot.dps and -slot.dps)
            ..dim..L("     有效生命 ","     EHP ")..delta(slot.ehp and -slot.ehp))
    end
    local y=77
    if row and row.beforeHit and row.afterHit then
        local text=L("物理最大承伤  ","Physical max hit  ")..("%.0f -> %.0f"):format(row.beforeHit,row.afterHit)
        if row.beforeBlock and row.afterBlock then
            text=text..L("       格挡率  ","       Block  ")..("%.1f%% -> %.1f%%"):format(row.beforeBlock,row.afterBlock)
        end
        c.hit=label(20,y,16,gold..text)
        y=y+26
    end
    if not row then
        for _,axis in ipairs({{"topDamage","伤害","DPS"},{"topDefence","生存","EHP"}}) do
            local best=slot[axis[1]]
            if best then
                local source=best.key:match("^unique:") and L("传奇","Unique") or slot.supplemented and L("同底材六词缀","Same base") or L("稀有模板","Rare")
                c[axis[1]]=label(20,y,15,gold..L(axis[2],axis[3])..L("参照  "," reference  ")..dim..source.."   "..white..
                    fit(title(best.item),w-475,15).."   "..pair(best)..(best.blocked and "   "..warm..best.blocked or ""))
                y=y+24
            end
        end
        y=y+8
    end
    Card.open(self.owner,self.report,slot.entry.name,row,slot.entry.label,c,w,y,function(controls,bottom)
        if row then controls.copy=self.owner:copyButton(20,bottom,184,row) end
        if row and not row.hard then
            self:button(controls,"try",216,bottom,194,L("加入手动试穿","Add to planner"),function()
                self.app:ClosePopup()
                self.owner:manual({key=row.key,label=row.label,item=row.item})
            end)
        end
    end)
end
function View:progress(c,y)
    local report=self.report
    c.progress=bar(20,y,self.width-40,3,function()
        return report.total>0 and report.done/report.total or 0
    end)
    c.counter=label(20,y-25,15,function()
        if report.total==0 then return dim..L("正在读取原版资料…","Loading PoB data...") end
        if report.filling then return dim..report.filling..L("    正在补算同底材稀有装备","    Checking a same-base rare") end
        if report.kind=="scan" then
            return dim..L("正在比较各部位    ","Comparing slots    ")..report.done.." / "..report.total
        end
        return dim..L("正在逐条试算词缀，已比较 ","Comparing affixes, tested ")..report.done..L(" 种组合"," combinations")
    end)
end
function View:pager(c,y,pages)
    if pages<=1 then return end
    local function go(n) self.page=n self:render() end
    self:button(c,"prev",20,y,76,L("上一页","Prev"),function() go(self.page-1) end).enabled=self.page>1
    c.page=label(111,y+4,16,self.page.." / "..pages)
    self:button(c,"next",183,y,76,L("下一页","Next"),function() go(self.page+1) end).enabled=self.page<pages
end
function View:home(c)
    local w,h=self.width,self.height
    local report=self.report
    local slots=report.slots
    local top=slots and slots[1]
    local n=math.max(3,math.floor((h-189)/34))
    local v=report.spirit.."/"..report.maxSpirit
    self:button(c,"quests",w-353,22,170,L("任务精魂 ","Quest Spirit ")..v,function()
        self:close()
        local b=report.build
        b.viewMode="TREE"
        local target=b.spec.nodes[46213]
        if target and target.isQuestReward then b.treeTab.jumpToNode=target end
    end,L("在天赋树中核对任务奖励。剧情精魂共 100 点，另有 10 点来自恩惠。","View quest rewards on the tree. Campaign Spirit totals 100, plus 10 from Uhtred's Boon."))
    self:button(c,"help",w-172,22,152,L("评分依据","Scoring"),function() self:help() end)
    if report.error then
        c.warn=label(20,29,18,warm..L("无法读取当前构筑，请检查配置后重算。","Check the build and recalculate."))
    elseif not slots then
        c.heading=label(20,27,19,gold..L("正在评估当前装备","Checking your gear"))
        self:progress(c,84)
    else
        local text=top and top.score and L("优先检查    ","Check first    ")..top.entry.label.."    "..rating(top.score)..L(" 分"," / 100")
            or L("目前没有可评分的装备","No comparable items equipped")
        c.heading=label(20,26,20,gold..fit(text,w-390,20))
        local hint=report.skillHint and report.skillHint..L("    ·    已排除与主技能冲突的武器。低分优先。","    ·    Incompatible weapons excluded. Lowest scores first.")
            or L("低分优先。悬停查看装备，点击查看评分依据。橙色提示需要搭配调整。",
                "Lowest score first. Hover for items, click for scores. Orange indicates a trade-off or requirement.")
        if report.squire then
            local out=report.scratch.calcsTab.mainOutput
            c.hint=label(20,62,16,(Engine.damage(out) and blue or warm)..fit(Engine.squireHint(out),w-40,16))
        else
            c.hint=label(20,62,16,dim..fit(hint,w-40,16))
        end
    end
    local x=math.max(396,w-470)
    local headings={{20,"评分","Score"},{140,"部位","Slot"},{240,"当前装备","Equipped"},{x,"换装建议","Upgrade advice"},{w-215,"查看方案","Explore"}}
    for j,col in ipairs(headings) do c["col"..j]=label(col[1],100,15,gold..L(col[2],col[3])) end
    local function get(i)
        local j=(self.page-1)*n+i
        return (slots or report.partial or {})[j]
    end
    for i=1,n do
        local j=(self.page-1)*n+i
        local e=slots and slots[j] and slots[j].entry or not slots and report.entries[j]
        if not e then break end
        local y=123+(i-1)*34
        local s=get(i)
        local function score() local row=get(i) return row and row.score end
        c["score"..i]=label(20,y+5,16,function()
            local num=score()
            return num and (num<80 and warm or num<95 and gold or good)..rating(num) or dim.."--"
        end)
        c["bar"..i]=bar(73,y+12,50,4,function() return (score() or 0)/100 end)
        c["slot"..i]=label(140,y+5,16,fit(e.label,96,16))
        local name=title(e.current)
        if slots and e.current then
            local worn=self:button(c,"worn"..i,235,y,x-248,colorCodes[e.current.rarity]..fit(name,x-263,19),function() self:inspect(s) end)
            Card.attach(worn,report,e.name)
        else
            c["name"..i]=label(240,y+5,16,dim..fit(name,x-254,16))
        end
        if slots then
            local plan=choice(s)
            local msg=s.reason
            local color=dim
            if s.supplemented then
                msg=s.best and L("查看同底材六词缀","See same-base rare") or L("仅同底材参照","Same base only")
                color=s.best and good or dim
            elseif s.best then
                local d=s.best.dps>=s.best.ehp
                msg=(d and L("伤害 ","DPS ")..pct(s.best.dps) or L("生存 ","EHP ")..pct(s.best.ehp))
                local other=d and s.best.ehp or s.best.dps
                if other and other<-.05 then msg=msg..(d and L("  生存 ","  EHP ") or L("  伤害 ","  DPS "))..pct(other) end
                color=other and other<-.05 and warm or good
            elseif plan and plan.blocked and s.score and s.score<100 then
                msg=plan.blocked
                color=warm
            end
            c["advice"..i]=label(x,y+5,15,color..fit(msg,w-230-x,15))
            local legend=self:button(c,"legend"..i,w-219,y,97,L("传奇榜","Uniques"),function()
                self.order=plan and (plan.ehp or 0)>(plan.dps or 0) and "defence" or "damage"
                self:select(j,"legend")
            end)
            legend.enabled=#s.unique>0 or s.filtered>0
            local rare=self:button(c,"rare"..i,w-116,y,96,L("六词缀","Affixes"),function() self:select(j,"craft") end)
            rare.enabled=e.current~=nil
        end
    end
    self:pager(c,h-49,math.ceil(#(slots or report.entries)/n))
    self:button(c,"recalc",w-467,h-49,116,L("重新评分","Rescan"),function() report:scan() self.page=1 self:render() end).enabled=not report.task
    self:button(c,"manual",w-342,h-49,185,L("手动试穿与预算","Try gear & budget"),function() self.owner:manual() end)
    self:button(c,"close",w-148,h-49,128,L("关闭","Close"),function() self:close() end)
end

function View:legend(c,slot)
    local w,h=self.width,self.height
    local function sort(key)
        self.order,self.page=key,1
        self:render()
    end
    local list=self.report:legendary(slot,self.order)
    local rows={}
    for _,row in ipairs(list) do
        if not self.onlySafe or not row.blocked then rows[#rows+1]=row end
    end
    self:button(c,"attack",20,104,124,L("伤害榜","Damage"),function() sort("damage") end).locked=self.order=="damage"
    self:button(c,"survive",152,104,124,L("生存榜","Survival"),function() sort("defence") end).locked=self.order=="defence"
    self:button(c,"safe",286,104,165,L("只看可直接换","No conflicts"),function()
        self.onlySafe=not self.onlySafe
        sort(self.order)
    end,L("排除会损失抗性、缺少属性或产生其他冲突的装备。","Hide stat, resistance and equipment conflicts.")).locked=self.onlySafe
    local counts=L("显示 %d / %d 件传奇","%d / %d uniques"):format(#rows,#list)
    if slot.filtered>0 then counts=counts..L("   ·   技能排除 %d"," · Skill excluded %d"):format(slot.filtered) end
    c.count=label(w-278,109,15,dim..fit(counts,260,15))
    local n=math.max(2,math.floor((h-259)/33))
    local x=w-537
    local headings={{20,"#","#"},{60,"装备名称 · 点击对比","Item · click to compare"},{x,"主技能 DPS","Skill DPS"},{x+105,"有效生命","EHP"},{x+201,"物理最大承伤","Phys. max hit"},{w-214,"换装条件","Requirements"},{w-90,"物品列表","Items"}}
    for j,col in ipairs(headings) do c["h"..j]=label(col[1],149,15,gold..heading(col,j,self.report.squire)) end
    for i=1,n do
        local pos=(self.page-1)*n+i
        local row=rows[pos]
        if not row then break end
        local y=174+(i-1)*33
        local hit=row.beforeHit and row.beforeHit>0 and row.afterHit and (row.afterHit/row.beforeHit-1)*100
        c["rank"..i]=label(20,y+5,15,(row.hard and dim or gold)..pos)
        local itemTitle=title(row.item)
        if row.item:GetPrimarySlot()=="Weapon 1" then itemTitle="["..tr(row.item.type).."] "..itemTitle end
        local name=self:button(c,"unique"..i,53,y,x-69,colorCodes[row.item.rarity]..fit(itemTitle,x-82,19),function()
            self:inspect(slot,row)
        end)
        Card.attach(name,self.report,slot.entry.name,row)
        c["dps"..i]=label(x,y+5,16,delta(row.dps))
        c["ehp"..i]=label(x+105,y+5,16,delta(row.ehp))
        c["hit"..i]=label(x+201,y+5,16,delta(hit))
        local reason=row.blocked or L("可直接换","No conflict")
        c["status"..i]=label(w-214,y+5,15,(row.blocked and warm or good)..fit(reason,116,15))
        c["copy"..i]=self.owner:copyButton(w-97,y,77,row,true)
    end
    if #rows==0 then
        local empty=#list==0 and slot.filtered>0
            and L("原版库没有符合当前主技能的传奇。可查看六词缀，或在手动试穿中粘贴装备。","No compatible uniques in PoB. Try rare affixes or paste an item in the planner.")
            or L("没有符合筛选条件的传奇。可查看稀有装备的六词缀建议。","No matches. Try the rare affix planner.")
        c.empty=label(20,196,16,dim..fit(empty,w-40,16))
    end
    c.note=label(20,h-84,15,dim..fit(L("与现装相比，冲突项排末尾。原版默认版本与数值，条件特效请点开核对。格挡可提高有效生命，未必提高单次承伤。",
        "Compared with current gear. Conflicts last. Check conditional effects. Block can raise EHP without increasing max hit."),w-40,15))
    self:pager(c,h-49,math.ceil(#rows/n))
end

function View:craft(c,slot)
    local w,h=self.width,self.height
    local report=self.report
    for i,m in ipairs({{"balanced","均衡","Balanced"},{"damage","伤害优先","Damage"},{"defence","生存优先","Survival"}}) do
        self:button(c,m[1],20+(i-1)*116,103,108,L(m[2],m[3]),function()
            self.goal=m[1]
            self:select(self.index,"craft")
        end).locked=self.goal==m[1]
    end
    self:button(c,"level",w-216,103,196,self.level and L("目标物等 82","Target level 82") or L("按当前物等","Current item level"),function()
        if self.level then self.level=nil else self.level=82 end
        self:select(self.index,"craft")
    end,L("切换现装物等与假设的 82 级新底材。","Switch between current item level and a level 82 base."))
    if report.task then
        self:progress(c,193)
        return
    end
    local output=report.drafts[report.key]
    local result=output and output.result
    if not result then
        c.failed=label(20,168,17,warm..fit(output and output.why or L("无法计算该底材。请尝试其他部位。","Cannot evaluate this base. Try another slot."),w-40,17))
        return
    end
    local line=tr(result.baseName)..L("   ·   物等 ","   ·   Item level ")..result.itemLevel
    if result.assumedLevel then line=line..L("（估算）"," (estimated)") end
    local row=copyTable(result.comparison,true)
    row.key,row.label="target:"..report.key,tr(result.baseName)
    local base=self:button(c,"base",20,140,w-405,colorCodes.RARE..fit(line,w-520,18)..white..L("    查看整件","    Inspect"),function()
        self:inspect(slot,row)
    end)
    Card.attach(base,report,slot.entry.name,row)
    c.combo=label(w-365,145,16,white..L("整件换上   ","Equipped   ")..pair(result))
    local warningText=result.blocked and L("换装前需处理  ","Check before swapping  ")..result.blocked
        or L("同底材稀有装备，不带符文。每次挑选一个词缀后重新计算。","Same base without runes. Each choice is recalculated.")
    c.warn=label(20,171,15,(result.blocked and warm or dim)..fit(warningText,w-40,15))
    local dx=w-350
    for i,col in ipairs({{20,"位置","Type"},{118,"目标词缀 · 可用最高档的中间值","Target mod · mid roll"},{dx,"伤害增幅","DPS"},{dx+101,"生存增幅","EHP"},{w-149,"作用","Role"}}) do
        c["col"..i]=label(col[1],200,15,gold..heading(col,i,report.squire))
    end
    local spacing=math.min(42,math.floor((h-327)/6))
    for i=1,6 do
        local prefix=i<=3
        local j=prefix and i or i-3
        local mod=(prefix and result.prefixes or result.suffixes)[j]
        local y=225+(i-1)*spacing
        local side=(prefix and L("前缀 ","Prefix ") or L("后缀 ","Suffix "))..j
        c["position"..i]=label(20,y+4,16,(prefix and blue or gold)..side)
        if mod then
            local msg=mod.text
            local tip=side..L("   ·   物等需求 ","   ·   Requires item level ")..mod.level.."\n"..msg
            self:button(c,"affix"..i,111,y,dx-124,fit(msg,dx-138,17),function()
                local dialog={}
                local parts={}
                for part in msg:gmatch("[^/]+") do parts[#parts+1]=fit(part,640,16) end
                for k,v in ipairs(parts) do dialog[k]=label(18,25+(k-1)*22,16,blue..v) end
                local y0=35+#parts*22
                dialog.level=label(18,y0,16,dim..L("最低物等  ","Minimum item level  ")..mod.level.."     "..pair(mod))
                self:button(dialog,"close",265,y0+35,142,L("返回","Back"),function() self.app:ClosePopup() end)
                self:popup(676,y0+77,side,dialog)
            end,tip,22)
            c["dps"..i]=label(dx,y+4,16,delta(mod.dps))
            c["ehp"..i]=label(dx+101,y+4,16,delta(mod.ehp))
            local role=mod.reason or ((mod.dps or 0)>(mod.ehp or 0) and L("提高伤害","Damage") or L("提高生存","Survival"))
            c["role"..i]=label(w-149,y+4,15,dim..fit(role,131,15))
        else
            c["skip"..i]=label(117,y+4,15,dim..L("没有可叠加的有效词缀","No further useful mod"))
        end
    end
    c.method=label(20,h-86,15,dim..fit(L("单条增幅对比无显性词缀的同底材，不能相加。整件增幅对比当前装备。点词缀可看详情。",
        "Each mod compares to a blank base. Do not add the gains. The full item compares to your equipped gear."),w-40,15))
    c.copy=self.owner:copyButton(20,h-49,184,row)
    self:button(c,"try",216,h-49,166,L("加入手动试穿","Add to planner"),function()
        self.owner:manual({key="target:"..report.key,item=result.item,label=tr(result.baseName)})
    end)
end

function View:render()
    local app=self.app
    if self.dialog and app.popups[1]==self.dialog then app:ClosePopup() end
    local w,h=math.max(746,math.min(1000,app.screenW-28)),math.max(488,math.min(608,app.screenH-42))
    self.width,self.height=w,h
    local c={}
    if self.screen=="home" then
        self:home(c)
    else
        local slots=self.report.slots
        local slot=slots[self.index]
        local e=slot.entry
        local function move(n)
            self:select(self.index+n,self.screen)
        end
        local function back()
            self.report.task,self.report.error=nil,nil
            self.page=math.floor((self.index-1)/math.max(3,math.floor((h-189)/34)))+1
            self.screen="home"
            self:render()
        end
        self:button(c,"left",20,24,38,"<",function() move(-1) end)
        c.slot=label(72,28,18,gold..fit(e.label,101,18))
        self:button(c,"right",185,24,38,">",function() move(1) end)
        if e.current then
            local name=dim..L("现装  ","Worn  ")..colorCodes[e.current.rarity]..fit(title(e.current),w-565,18)
            local worn=self:button(c,"equipped",239,24,w-493,name,function() self:inspect(slot) end)
            Card.attach(worn,self.report,e.name)
        else
            c.equipped=label(242,29,16,dim..title(nil))
        end
        self:button(c,"legend",w-238,24,104,L("传奇榜","Uniques"),function() self:select(self.index,"legend") end).locked=self.screen=="legend"
        self:button(c,"rare",w-127,24,107,L("六词缀","Affixes"),function() self:select(self.index,"craft") end).locked=self.screen=="craft"
        local info=L("现装评分 ","Current score ")..rating(slot.score)..L("    伤害分 ","    Damage ")..rating(slot.damageScore)
            ..L("    生存分 ","    Survival ")..rating(slot.defenceScore)
        if self.report.squire and not Engine.damage(self.report.scratch.calcsTab.mainOutput) then
            info=Engine.squireHint(self.report.scratch.calcsTab.mainOutput)
        end
        if e.base=="Weapon 1" and self.report.skillHint then info=info.."      "..self.report.skillHint end
        c.info=label(20,66,16,dim..fit(info,w-40,16))
        self:button(c,"close",w-178,h-49,158,L("返回装备评分","Back to gear"),back)
        if self.screen=="craft" then self:craft(c,slot) else self:legend(c,slot) end
    end
    self.dialog=self:popup(w,h,L("装备升级顾问","Gear Advisor"),c)
end
return View
