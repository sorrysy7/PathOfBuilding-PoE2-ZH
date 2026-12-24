-- One working copy per modal. A ranked row replaces the selected socket
-- in the current draft. The footer always compares the draft to the live item.
local Regalia=LoadModule("Adapter/CalcFixes/CraftRegalia")
local Bench={}
Bench.__index=Bench
local perPage=6
local gold,green,red,muted="^xE5C484","^x81DDAF","^xFF9779","^xA7B2C4"
local function L(zh,en) return ZhCN.active and zh or en end
local function tr(s) return ZhCN.active and ZhCN.translate(s) or s end
local function number(x)
    return type(x)=="number" and x==x and math.abs(x)<math.huge
end
local function delta(v,base)
    if not number(v) or not number(base) then return "^8-" end
    local d=v-base
    if math.abs(d)<0.005 then return "^8-" end
    return (d>0 and green or red)..string.format(math.abs(d)<10 and "%+.2f" or "%+.0f",d)
end
-- ButtonControl renders unlocalised labels at height - 4. Bound both
-- languages to the column; full text is available from the tooltip.
local function clip(text,width)
    text=StripEscapes(text):gsub("[\r\n]"," ")
    if DrawStringWidth(19,"VAR",text)<=width then return text end
    local out,used={},DrawStringWidth(19,"VAR","...")
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        used=used+DrawStringWidth(19,"VAR",ch)
        if used>width then break end
        out[#out+1]=ch
    end
    return table.concat(out).."..."
end
local function button(x,y,w,s,fn)
    return new("ButtonControl"):ButtonControl({"TOPLEFT",nil,"TOPLEFT"},{x,y,w,23},s,fn)
end
local function label(x,y,s,h)
    return new("LabelControl"):LabelControl({"TOPLEFT",nil,"TOPLEFT"},{x,y,0,h or 16},s)
end
local function name(item,i)
    if (item.itemSocketCount or 0)<i then return L("未开孔","No socket") end
    local rune=item.runes[i]
    if rune==Regalia.marker then return L("仅计华服","Count only") end
    return rune and rune~="None" and tr(rune) or L("空孔","Empty")
end
local function metric(output,key)
    if output and output.SquireActive and key=="CombinedDPS" then key="SquireDPS" end
    local value=output and output[key]
    return number(value) and value or nil
end
local function describe(v)
    return v and formatNumSep(string.format("%.0f",v)) or "-"
end
local function apply(self,it,why,i)
    self.error=why
    if not it then return end
    self.item=it
    self.index=math.max(1,math.min(i or self.index,it.itemSocketCount))
    self:refresh()
end

function Bench:refresh()
    local b=self.build
    local slot=b.itemsTab.slots[self.key]
    self.issue=nil
    self.page,self.pos=1,1
    self.rows,self.issue=self.api.list(b,self.item,self.index,self.key)
    self.current,self.calc=nil,nil
    self.outside=slot.inactive or slot.weaponSet and b.calcsTab.mainEnv.weaponSet~=slot.weaponSet
    if not self.outside then
        local ok,calc=pcall(b.calcsTab.GetMiscCalculator,b.calcsTab)
        if ok then self.calc=calc end
        self.current=self:measure(self.item)
        self.initial=self.initial or self.current
    end
    for _,row in ipairs(self.rows) do
        local terms={row.name,row.label,tr(row.name)}
        for _,line in ipairs(row.lines or {}) do
            terms[#terms+1]=line
            terms[#terms+1]=tr(line)
        end
        row.words=StripEscapes(table.concat(terms," ")):lower()
        row.title=clip(tr(row.name),230)
        row.effect=clip(row.lines and row.lines[1] and tr(row.lines[1]) or row.label,271)
        row.out=nil
        if row.name==(self.item.runes[self.index] or "None") then row.out=self.current end
    end
    self:filter()
end
function Bench:measure(item)
    if not self.calc then return end
    local ok,out=pcall(self.calc,{repSlotName=self.key,repItem=item},false)
    if ok and type(out)=="table" then return out end
end
function Bench:filter()
    local q=self.controls.zhAugmentSearch.buf:lower()
    self.filtered={}
    for _,row in ipairs(self.rows) do
        local match=not row.locked and row.name~="None" and row.name~=Regalia.marker
        for t in q:gmatch("%S+") do
            if not row.words:find(t,1,true) then match=false break end
        end
        if match then self.filtered[#self.filtered+1]=row end
    end
    self.page,self.pos=1,1
    self:sort()
end
function Bench:sort()
    local key=self.order
    table.sort(self.filtered,function(a,b)
        if key then
            local x=metric(a.out,key) or -math.huge
            local y=metric(b.out,key) or -math.huge
            if x~=y then return x>y end
        end
        return a.name<b.name
    end)
end
function Bench:busy()
    return self.current and self.pos<=#self.filtered
end
function Bench:step()
    -- Bound work per frame. Never run the whole rune database in a hover.
    local started=GetTime()
    for _=1,12 do
        if not self:busy() then return end
        local row=self.filtered[self.pos]
        if row.out==nil then
            local it=self.api.change(self.build,self.item,self.index,row.name,self.key)
            row.out=it and self:measure(it) or false
        end
        self.pos=self.pos+1
        if not self:busy() then self:sort() end
        if GetTime()-started>=12 then return end
    end
end
function Bench:change(rune)
    apply(self,self.api.change(self.build,self.item,self.index,rune,self.key))
end
function Bench:resize(direction)
    local n=self.item.itemSocketCount+direction
    local it,reason=self.api.resize(self.build,self.item,n,n<=self.original.itemSocketCount)
    apply(self,it,reason,direction>0 and n or self.index)
end
function Bench:commit()
    local b=self.build
    local tab=b.itemsTab
    if b~=self.app.modes.BUILD or tab~=self.tab or tab.activeItemSet~=self.set
        or tab.slots[self.key].selItemId~=self.original.id or tab.items[self.original.id]~=self.original
        or (tab.displayItem and tab.displayItem.id==self.original.id) then
        self.error=L("装备已变动，请关闭窗口后重新打开。","Equipment changed. Close and reopen this window.")
        return
    end
    if self.item==self.original or self.item.id~=self.original.id then return end
    tab:AddItem(self.item,true)
    tab:PopulateSlots()
    tab:AddUndoState()
    b.buildFlag=true
    b.viewMode="ITEMS"
    self.app:ClosePopup()
end

function Bench:tooltip(tip,row)
    tip:Clear()
    if not row then return end
    tip:AddLine(16,gold..tr(row.name))
    if tr(row.name)~=row.name then tip:AddLine(14,muted.."原名  "..row.name) end
    if row.req and row.req>1 then tip:AddLine(14,"^7"..L("需求等级 ","Required level ")..row.req) end
    if row.limit then tip:AddLine(14,"^7"..L("装备总上限 ","Equipped limit ")..row.limit) end
    if row.isSocketBound then tip:AddLine(14,red..L("镶嵌后绑定孔位","Binds to socket")) end
    for i,line in ipairs(row.lines or {}) do
        local source=row.modLines and row.modLines[i]
        local mods,extra=modLib.parseMod(source and source.line or line)
        tip:AddLine(15,((not mods or extra) and red or "^7")..tr(line))
        if not mods or extra then tip:AddLine(14,red..L("该行可能未完整计入","May be partly unsupported")) end
    end
    if self.current and row.out then
        self.build:AddStatComparesToTooltip(tip,self.current,row.out,L("\n^7替换当前孔的变化","\n^7Replacing this socket"))
    end
end

function Bench.new(owner,b,item,key,slotName,api)
    local app=owner.app
    local linked=b.calcsTab.mainOutput.SquireActive
    local zhDps,enDps=linked and "侍从秒伤" or "综合 DPS",linked and "Squire DPS" or "DPS"
    local c={}
    local self=setmetatable({build=b,app=app,tab=b.itemsTab,set=b.itemsTab.activeItemSet,
        key=key,controls=c,original=item,item=item,index=1,api=api},Bench)
    local function close() app:ClosePopup() end
    local function pages() return math.max(1,math.ceil(#self.filtered/perPage)) end
    c.back=button(18,26,112,L("返回装备","Back"),function()
        close()
        owner.manager:open(owner.id)
    end)
    c.back.enabled=function() return self.item==self.original end
    c.name=button(138,26,246,function()
        return clip(slotName.."  /  "..tr(item.name or item.baseName),236)
    end,function() end)
    c.name.tooltipFunc=function(tip)
        tip:Clear()
        b.itemsTab:AddItemTooltip(tip,self.item,b.itemsTab.slots[key],nil,465)
    end
    c.corrupt=button(392,26,130,function()
        return L("腐化至 ","Corrupt to ")..api.corruptLimit(self.item)..L(" 孔"," slots")
    end,function()
        local draft,reason=api.corrupt(b,self.item)
        apply(self,draft,reason,draft and draft.itemSocketCount)
    end)
    c.corrupt.enabled=function() return api.canCorrupt(self.item) end
    c.corrupt.shown=function() return api.corruptLimit(self.item)>0 end
    c.corrupt.tooltipText=L("模拟普通孔开满后，腐化再增加一个空孔。点击应用后才会修改装备。",
        "Simulate one extra corruption socket after normal sockets. Apply to commit.")
    c.count=label(537,29,function()
        return gold..L("孔位 ","Sockets ")..self.item.itemSocketCount.." / "..api.capacity(self.item)
    end)
    c.add=button(669,26,41,"+",function() self:resize(1) end)
    c.remove=button(720,26,41,"-",function() self:resize(-1) end)
    c.add.enabled=function() return not self.item.corrupted and self.item.itemSocketCount<api.capacity(self.item) end
    c.remove.enabled=function() return self.item.itemSocketCount>0 and not (self.item.mirrored or self.item.sanctified or self.item.corrupted or self.item.doubleCorrupted) end
    c.add.tooltipText=L("新增一个空孔","Add an empty socket")
    c.remove.tooltipText=L("移除最后一个空孔","Remove the empty last socket")
    local available=math.max(api.capacity(item),api.canCorrupt(item) and api.corruptLimit(item) or 0)
    local w=math.floor(622/math.max(2,available))
    for i=1,math.min(6,available) do
        local change=button(18+(i-1)*w,62,w-6,function() return clip(i.."   "..name(self.item,i),w-14) end,function()
            self.index=i
            self.error=nil
            self:refresh()
        end)
        change.enabled=function() return i<=self.item.itemSocketCount end
        change.locked=function() return self.index==i and i<=self.item.itemSocketCount end
        change.tooltipText=function() return name(self.item,i) end
        c["socket"..i]=change
    end
    c.clear=button(640,62,121,L("卸下此孔","Remove"),function() self:change("None") end)
    c.clear.enabled=function()
        local rune=self.item.runes[self.index]
        return rune and rune~="None" and not self.issue
    end
    c.zhAugmentSearch=new("EditControl"):EditControl({"TOPLEFT",nil,"TOPLEFT"},{18,100,326,23},"",
        L("搜名称或效果，如 火焰抗性","Search name or modifier"),"%c",100,function() self:filter() end,nil,nil,true)
    for i,entry in ipairs({{"NAME","名称","Name"},{"CombinedDPS",zhDps,linked and enDps or "Combined DPS"},{"TotalEHP","有效生命池","Effective HP"}}) do
        local sort=entry[1]~="NAME" and entry[1] or nil
        local btn=button(353+(i-1)*137,100,131,L(entry[2],entry[3]),function()
            self.order=sort
            -- Reordering a partially evaluated list moves pending rows. Rescan
            -- from the beginning, reusing any completed comparisons.
            self.page,self.pos=1,1
            self:sort()
        end)
        btn.enabled=function() return not sort or self.current~=nil end
        btn.locked=function() return self.order==sort end
        c[entry[1]]=btn
    end
    c.instructions=label(18,137,function()
        if self.error or self.issue then return red..(self.error or self.issue) end
        if self.outside then return gold..L("主技能使用了其他武器组，暂不显示收益。","Main skill uses another set. Preview unavailable.") end
        if not self.current then return red..L("无法试算，未显示收益。","Preview unavailable.") end
        if #self.filtered==0 then return muted..L("无匹配的增幅器，请清空搜索或切换孔位。","No match. Clear the search or try another socket.") end
        if self:busy() then return muted..L("正在计算当前孔的替换效果  ","Comparing replacements  ")..(self.pos-1).." / "..#self.filtered end
        return muted..L("点击候选试镶。右侧为替换当前孔后的变化，底部为整件与原装备对比。",
            "Click to preview. Rows compare one socket. Totals compare the whole item.")
    end,15)
    c.aug=label(19,166,gold..L("增幅器","Augment"))
    c.mod=label(268,166,gold..L("效果  ·  悬停查看全部","Effect  /  hover for details"))
    c.dps=label(563,166,gold..L(zhDps,enDps))
    c.hp=label(671,166,gold..L("有效生命池","Effective HP"))
    for i=1,perPage do
        local function row() return self.filtered[(self.page-1)*perPage+i] end
        local y=189+(i-1)*29
        local function pick() local r=row() if r then self:change(r.name) end end
        local a=button(18,y,240,function() return row() and row().title or "" end,pick)
        local effect=button(266,y,281,function() return row() and row().effect or "" end,pick)
        a.shown=function() return row()~=nil end
        a.enabled=function() return not (self.order and self:busy()) end
        effect.enabled=a.enabled
        a.tooltipFunc=function(tip) self:tooltip(tip,row()) end
        a.locked=function() return row() and row().name==self.item.runes[self.index] end
        effect.shown,effect.tooltipFunc,effect.locked=a.shown,a.tooltipFunc,a.locked
        c["choice"..i],c["effect"..i]=a,effect
        for j,k in ipairs({"CombinedDPS","TotalEHP"}) do
            c[k..i]=label(j==1 and 563 or 671,y+3,function()
                local r=row()
                if not r then return "" end
                if r.out==nil and self.current then return "^8..." end
                return delta(metric(r.out,k),metric(self.current,k))
            end)
        end
    end
    c.prev=button(18,368,89,L("上一页","Prev"),function() self.page=self.page-1 end)
    c.next=button(194,368,89,L("下一页","Next"),function() self.page=self.page+1 end)
    c.prev.enabled=function() return self.page>1 end
    c.next.enabled=function() return self.page<pages() end
    c.page=label(118,371,function() return self.page.." / "..pages() end)
    c.note=label(314,372,function()
        return muted..L("悬停查看详情，红字可能未计入。应用后可按 Ctrl + Z 撤销。",
            "Red effects may be unsupported. Ctrl + Z undoes changes.")
    end,14)
    for j,stat in ipairs({{"CombinedDPS",zhDps,enDps},{"TotalEHP","有效生命池","Effective HP"},{"Armour","护甲","Armour"},
                          {"Life","生命","Life"},{"EnergyShield","能量护盾","ES"},{"Evasion","闪避","Evasion"}}) do
        c["total"..j]=label(18+((j-1)%3)*254,408+math.floor((j-1)/3)*25,function()
            local v0,v1=metric(self.initial,stat[1]),metric(self.current,stat[1])
            return muted..L(stat[2],stat[3]).."   ^7"..describe(v0).."  "..L("→","->").."  "..describe(v1)
        end,15)
    end
    local bottom=467
    if Regalia.is(item) then
        c.regalia=label(18,460,function() return gold..clip(Regalia.describe(self.item),738) end,15)
        c.fill=button(155,494,170,L("补记此孔已镶嵌","Mark filled"),function() self:change(Regalia.marker) end)
        c.fill.enabled=function()
            local rune=self.item.runes[self.index]
            return not self.issue and (not rune or rune=="None")
        end
        c.fill.tooltipText=L("仅用于旧档丢失名称且确认已镶嵌的孔。只计算华服词缀，选中真实增幅器可补全自身效果。",
            "For a known filled socket with a missing name. Grants chest bonuses only. Choose the actual augment for its stats.")
        bottom=494
    end
    c.reset=button(18,bottom,124,L("恢复原装备","Reset"),function() apply(self,self.original,nil,1) end)
    c.reset.enabled=function() return self.item~=self.original end
    c.save=button(490,bottom,143,L("应用到装备","Apply to item"),function() self:commit() end)
    c.save.enabled=c.reset.enabled
    c.close=button(646,bottom,115,L("取消","Cancel"),close)
    self:refresh()
    self.dialog=owner.manager:popup(owner.id,780,bottom+42,L("增幅器试算","Compare augments"),c,nil,nil,"close")
    return self
end
return Bench
