-- Simulations stay local. Only the explicit Add to Items action edits a build.
local Engine = LoadModule("Adapter/GearAdvisor/Engine")
local Session = LoadModule("Adapter/GearAdvisor/Session")
local Overview = LoadModule("Adapter/GearAdvisor/Overview")
local Card = LoadModule("Adapter/GearAdvisor/ItemCard")
local Equipment = LoadModule("Adapter/GearAdvisor/Equipment")
local Advisor = {}
local id = "gear-advisor"
local gold, muted, green, orange = "^xE5C484", "^xA7B2C4", "^x79DCAC", "^xFFA87F"
local left = {"TOPLEFT", nil, "TOPLEFT"}
local function L(zh, en) return ZhCN.active and zh or en end
local function label(x,y,text,height)
    return new("LabelControl"):LabelControl(left,{x,y,0,height or 16},text)
end
local function clean(text)
    return (tostring(text or ""):gsub("%^x%x%x%x%x%x%x",""):gsub("%^%d",""):gsub("[%c^]"," "))
end
local function clip(text,width,h)
    if ZhCN.active then text=ZhCN.translate(text) end
    if DrawStringWidth(h,"VAR",text)<=width then return text end
    local pixels,parts=DrawStringWidth(h,"VAR","..."),{}
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        pixels=pixels+DrawStringWidth(h,"VAR",ch)
        if pixels>width then break end
        parts[#parts+1]=ch
    end
    return table.concat(parts).."..."
end
local function number(n)
    if not n or n~=n then return "-" end
    if math.abs(n)==math.huge then return "inf" end
    return ("%.1f"):format(n):gsub("%.0$","")
end
local function change(n)
    if not n then return muted.."--" end
    return (n>0 and green or n<0 and orange or muted)..("%+.2f%%"):format(n)
end
local function coin(n)
    return n and ("%.3f"):format(n):gsub("0+$",""):gsub("%.$","") or "?"
end
local messages={
    invalid={"请复制完整英文装备文本。暂不支持药剂、护符和珠宝。","Copy a complete English equipment item. No flasks, charms or jewels."},
    duplicate={"这件装备已在候选中。","Item already added."},
    limit={"最多可粘贴 100 件装备。","Limit of 100 pasted items."},
    changed={"构筑已变化，已重置计划和价格。","Build changed. Plan and prices cleared."},
    stepError={"这一步无法模拟，已撤销。","Could not preview that step. Reverted."},
    previewError={"无法建立试穿副本，请检查构筑后重试。","Preview unavailable. Check your build and try again."},
}
function Advisor:init(app,manager)
    self.app,self.manager=app,manager
end
function Advisor:button(x,y,w,text,fn,h)
    return new("ButtonControl"):ButtonControl(left,{x,y,w,h or 24},text,self.manager:guard(id,fn))
end
function Advisor:showAdded(item,row)
    local tab=self.session.itemsTab
    local slot=tab.slots[row.slot]
    local set=slot and slot.weaponSet
    local target=row.slotLabel or row.slot
    local tip=L("在「"..target.."」下拉框中换装。","Equip via "..target.." dropdown.")
    if set then
        local group=string.rep("I",set)
        local hand=target:match("^%S+")
        if set~=tab.activeItemSet.weaponSet then
            tip=L("先切到武器组 "..group.."，再换"..hand.."。",
                  "Switch to set "..group.." first, then equip.")
        else
            tip=L("在武器组 "..group.." 的"..hand.."下拉框中换装。",
                  "Equip via "..hand.." dropdown in set "..group..".")
        end
    end
    local message=L("已加入物品列表，未穿戴","Added to Items · Unequipped")
        .."\n"..gold..clip(clean(item.name),284,16).."^7\n"..tip
    -- Native toasts stay until dismissed. Keep only the latest copy receipt
    -- so consecutive clicks never leave an older item's name on screen.
    local queue=self.app.toastMessages
    local index=self.lastReceipt and isValueInArray(queue,self.lastReceipt)
    queue[index or #queue+1]=message
    self.lastReceipt=message
end
function Advisor:copyButton(x,y,width,row,compact)
    local b=self:button(x,y,width,compact and L("复制","Add") or L("复制到物品列表","Add to Items"),function()
        local app,session=self.app,self.session
        if app.mode~="BUILD" or app.modes.BUILD.itemsTab~=session.itemsTab then return end
        local added=Equipment.add(session.build,row.item)
        if not added then
            app:OpenMessagePopup(L("复制失败","Unable to add item"),
                L("无法完整读取这件装备，物品列表未改变。","Could not reproduce the item. Nothing was added."))
            return
        end
        while app.popups[1] and app.popups[1].pluginOwner==self do app:ClosePopup() end
        self.dialog,self.overview.dialog,session.scratch=nil,nil,nil
        self.reveal=added.id
        self:showAdded(added,row)
    end)
    b.tooltipText=L("添加一件独立副本并打开物品页，当前装备不变。","Add one copy to this build and open Items. Equipped gear stays unchanged.")
    return b
end

function Advisor:money(row)
    local s,app=self.session,self.app
    local amount=row and row.price or nil
    if not row then amount=s.budget end
    local c={}
    local title=row and L("装备报价","Item price") or L("总预算","Total budget")
    local function close() app:ClosePopup() end
    c.prompt=label(22,31,row and clip(clean(row.label),370,16) or L("包括所有已模拟的步骤","Includes all planned steps"))
    c.input=new("EditControl"):EditControl(left,{22,60,240,28},amount and coin(amount) or "","", "^0-9.",10)
    c.unit=label(276,66,"Divine (D)")
    c.help=label(22,104,muted..L("最多三位小数。留空清除数值。","Up to three decimals. Leave blank to clear."))
    c.save=self:button(22,144,174,L("确定","Save"),function()
        local raw=c.input.buf
        local n=tonumber(raw)
        if raw~="" and (not n or n<0 or n>999999 or not raw:match("^%d*%.?%d*$") or raw:match("%.%d%d%d%d")) then
            c.help.label=orange..L("请输入 0 到 999999，最多三位小数。","Use 0 to 999999, up to three decimals.")
            return
        end
        if row then
            s.prices[row.key]=n
        else
            if n and (s.unknown or s.spent-n>1e-9) then
                c.help.label=orange..L("请先撤销未定价或超支的步骤。","Undo unpriced or over-budget steps first.")
                return
            end
            s.budget=n
        end
        s.message=nil
        s:rank()
        close()
    end)
    c.cancel=self:button(210,144,174,L("取消","Cancel"),close)
    self.manager:popup(id,406,190,title,c,"save","input","cancel")
end

local function planText(s)
    local lines={}
    for i,r in ipairs(s.steps) do
        lines[i]=i..".  "..r.slotLabel.."  "..clip(clean(r.label),310,16).."   "..coin(r.price).." D"
    end
    return table.concat(lines,"\n")
end
function Advisor:open()
    local app=self.app
    local build=app.modes.BUILD
    if app.mode~="BUILD" or not build or not build.itemsTab or not build.calcsTab or not build.calcsTab.mainOutput then
        app:OpenMessagePopup(L("装备升级顾问","Gear Advisor"),L("请先打开一个构筑。","Open a build first."))
        return
    end
    if not self.session or self.session.itemsTab~=build.itemsTab then self.session=Session.new(build) end
    if not self.overview or self.overview.itemsTab~=build.itemsTab then
        self.overview=Overview.new(self,build)
    end
    self.overview:show()
end

function Advisor:manual(candidate)
    local app=self.app
    local s=self.session
    local build=s.build
    if s.revision and s.revision~=build.outputRevision then s.steps,s.prices={},{} end
    if candidate then
        s.bySlot,s.examples,s.autoExamples=false,false,false
        -- A target's key identifies the slot and strategy, not the base or
        -- rolled affixes. Re-adding it must use the currently previewed item.
        for i,item in ipairs(s.pasted) do
            if item.key==candidate.key then table.remove(s.pasted,i) break end
        end
        table.insert(s.pasted,1,candidate)
    end
    s:refresh()
    local w=math.max(748,math.min(928,app.screenW-26))
    local count=math.max(3,math.min(10,math.floor((app.screenH-298)/31)))
    local bottom=144+count*31
    local c={}
    local function ready() return not s.busy end
    local function add(key,x,y,width,title,fn,help)
        c[key]=self:button(x,y,width,title,fn)
        c[key].tooltipText=help
        return c[key]
    end
    local modes={{"damage","伤害","Damage"},{"defence","生存","Survival"},{"value","性价比","Value"}}
    for i,mode in ipairs(modes) do
        local key=mode[1]
        local btn=add(key,18+(i-1)*94,26,90,function() return L(mode[2],mode[3]) end,function()
            s.mode,s.message=key,nil
            s:rank()
        end)
        btn.locked=function() return s.mode==key end
        btn.enabled=ready
    end
    c.value.tooltipText=function()
        return L("每神圣石收益 = (DPS 增幅 + 有效生命增幅) / 2 / 价格。\n两项等权，负收益也计入。需要正数报价。",
            "Value per Divine = (DPS % + EHP %) / 2 / price.\nBoth gains and losses count. Enter a positive price.")
    end
    add("budget",312,26,162,function()
        return L("预算 ","Budget ")..(s.budget and coin(s.budget).." D" or L("不限","Any"))
    end,function() self:money() end).enabled=ready
    add("templates",w-260,26,119,function() return L("参考装备","Templates") end,function()
        s.examples,s.autoExamples=not s.examples,false
        s:refresh()
    end,function() return L("包含原版稀有装备库模板，仅供比较。没有实时市场价格。","Include rare templates from PoB. No live listings.") end).locked=function() return s.examples end
    add("paste",w-135,26,117,function() return L("粘贴装备","Paste item") end,function()
        s.message=s:paste(Paste())
    end,function() return L("每次粘贴一件英文装备。仅在本次构筑中试穿。","Paste an English item. Your build will not be edited.") end)
    c.source=label(18,64,function()
        local notice=messages[s.message]
        if notice then return orange..clip(L(notice[1],notice[2]),w-294,16) end
        if s.waiting then return gold..L("正在加载原版参考装备…","Loading rare templates...") end
        if s.busy then return gold..L("正在试穿  ","Evaluating  ")..(s.cursor-1).." / "..#s.queue end
        local msg=L("候选 %d 件   ·   可推荐 %d / %d 种换法","%d items   ·   %d / %d upgrades"):format(#s.queue,s.valid,#s.results)
        if s.spirit and s.spirit<0 then
            msg=msg..orange..L("   ·   请核对任务奖励","   ·   Check quest rewards")
        end
        if s.filtered>0 then msg=msg..L("   ·   主技能不适用 %d","   ·   Skill excluded %d"):format(s.filtered) end
        if s.failed>0 then msg=msg..L("   ·   模拟失败 %d","   ·   %d failed"):format(s.failed) end
        return muted..clip(msg,w-294,16)
    end)
    c.balance=label(w-272,64,function()
        local amount=s.budget and math.max(0,s.budget-s.spent) or s.spent
        return gold..(s.budget and L("剩余 ","Left ") or L("已用 ","Spent "))..coin(amount).." D"..(s.unknown and L(" + 未定价"," + unknown") or "")
    end)
    c.rule=label(18,88,function()
        local out=(s.scratch or build).calcsTab.mainOutput
        if out.SquireActive then
            if s.mode=="value" and Engine.damage(out) then
                return gold..L("每 D 收益 = (侍从预估 DPS 增幅 + 骑士有效生命增幅) / 2 / 报价。",
                    "Value = (est. Squire DPS % + Knight EHP %) / 2 / price.")
            end
            return (Engine.damage(out) and gold or orange)..clip(Engine.squireHint(out),w-36,15)
        end
        if s.mode=="value" then
            return gold..L("每 D 收益 = (主技能 DPS 增幅 + 有效生命增幅) / 2 / 报价。点击价格填入神圣石数量。","Value = (skill DPS % + EHP %) / 2 / price. Click a price to enter Divines.")
        end
        return muted..L("保护元素抗性与装备需求。悬停看装备，点名称对比，点价格填入报价。参考装备来自原版稀有装备库。",
            "Protects resists and requirements. Click names for details or prices to edit. Templates are PoB rares.")
    end,15)
    local dx,ex,px,rx=w-520,w-425,w-333,w-241
    local cols={{18,"#","#"},{49,"部位","Slot"},{145,"候选装备","Candidate"},{dx,"主技能 DPS","Skill DPS"},{ex,"有效生命","EHP"},{px,"价格 (D)","Price (D)"},{rx,"建议","Verdict"}}
    for i,col in ipairs(cols) do
        c["head"..i]=label(col[1],116,function()
            if i==7 and s.mode=="value" then return gold..L("每 D 收益","Gain / D") end
            if build.calcsTab.mainOutput.SquireActive then
                if i==4 then return gold..L("侍从 DPS","Squire DPS") end
                if i==5 then return gold..L("骑士生存","Knight EHP") end
            end
            return gold..L(col[2],col[3])
        end,15)
    end
    for i=1,count do
        local y=140+(i-1)*31
        local function pos() return (s.page-1)*count+i end
        local function row() return s.results[pos()] end
        local function shown() return row()~=nil end
        local function cell(name,x,fn)
            local a=label(x,y+5,function() local r=row() return r and fn(r) or "" end,15)
            a.shown=shown
            c[name..i]=a
        end
        cell("rank",18,function(r) return (r.reason and muted or gold)..pos() end)
        cell("slot",49,function(r) return clip(r.slotLabel,90,15) end)
        cell("dps",dx,function(r) return change(r.dps) end)
        cell("ehp",ex,function(r) return change(r.ehp) end)
        cell("reason",rx,function(r)
            if r.reason then return orange..clip(r.reason,135,15) end
            if s.mode=="value" then return green..("%.2f%%"):format(r.score) end
            return green..(pos()==1 and L("优先推荐","Top pick") or L("可升级","Upgrade"))
        end)
        local function info()
            local r=row()
            if not r then return end
            local t={}
            local numbers=(r.squire and L("侍从预估 DPS  ","Est. Squire DPS  ") or L("主技能 DPS  ","Skill DPS  "))
                ..number(r.beforeDps).." -> "..number(r.afterDps)
                ..(r.squire and L("     骑士有效生命  ","     Knight EHP  ") or L("       有效生命  ","       EHP  "))
                ..number(r.beforeEhp).." -> "..number(r.afterEhp)
            t.summary=label(20,26,numbers,16)
            local reason=#r.warnings>0 and table.concat(r.warnings," / ") or r.reason
            if reason then t.reason=label(20,52,orange..clip(reason,w-40,15),15) end
            Card.open(self,s,r.slot,r,r.slotLabel,t,w,reason and 79 or 55,function(controls,bottom)
                controls.copy=self:copyButton(20,bottom,190,r)
            end)
        end
        local name=add("item"..i,140,y,dx-152,function()
            local r=row()
            if not r then return "" end
            local prefix=r.key:match("^rare:") and L("[参考] ","[DB] ") or r.key:match("^paste:") and L("[粘贴] ","[+] ") or r.key:match("^unique:") and L("[传奇] ","[U] ") or r.key:match("^target:") and L("[目标] ","[R] ") or ""
            return colorCodes[r.item.rarity]..clip(prefix..clean(r.label),dx-162,19)
        end,info)
        Card.attach(name,s,nil,row)
        name.shown=shown
        local price=add("price"..i,px-4,y,81,function()
            local r=row()
            return r and r.price and coin(r.price) or L("填价","Set")
        end,function() self:money(row()) end)
        price.shown=shown
        local step=add("step"..i,w-101,y,83,function() return L("试穿","Try") end,function() s:step(row()) end)
        step.shown=shown
        step.enabled=function() local r=row() return r and not r.reason end
        step.tooltipText=function() return L("加入临时计划，按新属性和剩余预算重新排序。","Preview this item and rank again with the remaining budget.") end
    end
    c.empty=new("LabelControl"):LabelControl(nil,{0,154+math.floor(count*11),0,17},function()
        if s.busy then return muted..L("正在计算装备变化…","Calculating upgrades...") end
        if s.filtered>0 then return orange..L("当前主技能无法使用这些候选武器，请检查技能与武器组。","No compatible weapons. Check your main skill and weapon set.") end
        if #s.steps>0 then return muted..L("没有剩余的可替换部位。可撤销上一步或粘贴其他装备。","No more slots to compare. Undo a step or paste a different item.") end
        return muted..L("没有可比较的装备。请粘贴英文装备文本，或开启参考装备。","Paste an English item or enable templates to compare upgrades.")
    end)
    c.empty.shown=function() return #s.results==0 end
    local function pages() return math.max(1,math.ceil(#s.results/count)) end
    add("prev",18,bottom,72,function() return L("上页","Prev") end,function() s.page=s.page-1 end).enabled=function() return s.page>1 end
    c.page=label(105,bottom+4,function() return s.page.." / "..pages() end)
    add("next",182,bottom,72,function() return L("下页","Next") end,function() s.page=s.page+1 end).enabled=function() return s.page<pages() end
    local best=add("best",272,bottom,152,function() return L("每部位最佳","Best per slot") end,function()
        s.bySlot=not s.bySlot
        s:rank()
    end,function() return L("每个部位只显示排名最高的一件。关闭后可为其他候选填价。","Show the top item for each slot. Turn off to price other items.") end)
    best.locked=function() return s.bySlot end
    best.enabled=ready
    add("undo",w-268,bottom,122,function() return L("撤销上一步","Undo step") end,function()
        table.remove(s.steps)
        s:refresh()
    end).enabled=function() return #s.steps>0 end
    add("reset",w-140,bottom,122,function() return L("重置计划","Reset plan") end,function()
        s.steps={}
        s:refresh()
    end).enabled=function() return #s.steps>0 end
    c.plan=label(18,bottom+40,function()
        if #s.steps==0 then return muted..L("仅模拟，原装备和存档不变。每试穿一件会重新计算下一步。","Preview only. Each step recalculates the remaining upgrades without editing your build.") end
        local first,last=s.steps[1],s.steps[#s.steps]
        local summary=L("已试穿 %d 件","%d planned"):format(#s.steps).."    DPS  "..number(first.beforeDps).." -> "..number(last.afterDps)
            ..L("    有效生命  ","    EHP  ")..number(first.beforeEhp).." -> "..number(last.afterEhp)
        return gold..clip(summary,w-36,16)
    end)
    add("history",18,bottom+72,165,function() return L("查看试穿顺序","View plan") end,function()
        local t={plan=label(20,28,planText(s),16)}
        local y=52+#s.steps*16
        t.close=self:button(206,y,168,L("关闭","Close"),function() app:ClosePopup() end)
        self.manager:popup(id,580,y+44,L("试穿顺序","Preview steps"),t,"close",nil,"close")
    end).enabled=function() return #s.steps>0 end
    add("clear",195,bottom+72,162,function() return L("清空临时装备","Clear extras") end,function()
        for _,item in ipairs(s.pasted) do s.prices[item.key]=nil end
        s.pasted={}
        s:refresh()
    end).enabled=function() return #s.pasted>0 and #s.steps==0 end
    add("close",w-141,bottom+72,123,function() return L("关闭","Close") end,function()
        app:ClosePopup()
        self.dialog=nil
        s.scratch=nil
    end)
    self.dialog=self.manager:popup(id,w,bottom+116,function()
        if build.calcsTab.mainOutput.SquireActive then
            return L("手动试穿与预算 · 侍从预估伤害 / 骑士生存","Try Knight gear · Est. Squire DPS / Knight EHP")
        end
        return L("手动试穿与预算","Try gear & budget")
    end,c,nil,nil,"close")
end

function Advisor:tick()
    if not self.session then return end
    if self.app.mode~="BUILD" or self.app.modes.BUILD.itemsTab~=self.session.itemsTab then
        self:shutdown()
    elseif self.reveal then
        if self.session.build.viewMode~="ITEMS" or Equipment.reveal(self.session.itemsTab,self.reveal) then
            self.reveal=nil
        end
    elseif self.dialog and self.app.popups[1]==self.dialog then
        self.session:tick()
    elseif self.overview then
        self.overview:tick()
    end
end
function Advisor:shutdown()
    self.reveal,self.lastReceipt=nil,nil
    self.session,self.dialog,self.overview=nil,nil,nil
end
return Advisor
