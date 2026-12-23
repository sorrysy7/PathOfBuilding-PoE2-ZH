-- 0.26.0 shipped the 1_0 tree without recipes. Preserve the native Item,
-- NotableDBControl, power-stat definitions, replacement calculator and undo.
local recipes = LoadModule("Adapter/CalcFixes/CraftRecipes")
local A = {}
A.__index = A

local materials = {"Ire","Guilt","Greed","Paranoia","Envy","Disgust","Despair",
    "Fear","Suffering","Isolation","Contempt","Ferocity","Melancholy"}
local short = {"愤怒","内疚","贪婪","偏执","嫉妒","憎恶","绝望",
    "恐惧","痛苦","孤独","轻蔑","凶残","悲哀"}
local names = {}
for i,key in ipairs(materials) do names[key] = short[i] end
local function L(zh,en) return ZhCN.active and zh or en end
local function tr(s) return ZhCN.active and ZhCN.translate(s) or s end
local function ink(s) return "^xF1CE92"..s end
local function recipeText(recipe)
    local parts = {}
    for i,key in ipairs(recipe) do parts[i] = L(names[key] or key,key) end
    return table.concat(parts, " + ")
end

-- Upstream resolves Allocates by lowercase display name, not node ID.
-- Only the two ambiguous pairs on this tree need explicit identities.
local ambiguous = {[19183]="Strike True",[45177]="Strike True",[1155]="Devastation",[48006]="Devastation"}
local function rawName(node)
    if ambiguous[node.id] == node.dn then return node.dn.." #"..node.id end
    -- 37742 and 46683 have a trailing space in the tree but the item parser
    -- trims it. Do not edit their shared name or the original lookup.
    return (node.dn:gsub("%s+$",""))
end
local function label(value)
    local name,id = value:match("^(.-) #(%d+)$")
    return name and tr(name).." #"..id or tr(value)
end
local function oldAmbiguous(name)
    return name=="Strike True" or name=="Devastation"
end

-- Other enchantments are not oil slots. Preserve them and their relative
-- order when replacing one oil, including on multi-instill uniques.
local function slots(item)
    local list = {}
    for i,line in ipairs(item.enchantModLines or {}) do
        local name = line.line:match("^Allocates (.+)$")
        if name then list[#list+1] = {index=i,name=name} end
    end
    return list
end
local function capacity(item)
    return item.canHaveFourEnchants and 4 or item.canHaveThreeEnchants and 3 or item.canHaveTwoEnchants and 2 or 1
end
local function snapshot(item)
    -- Item:BuildRaw may update the scalar on a rune. Never touch the live item.
    local copy = setmetatable(copyTable(item,true),getmetatable(item))
    if copy.Object==item then copy.Object=copy end
    copy.runeModLines={}
    for i,line in ipairs(item.runeModLines or {}) do copy.runeModLines[i]=copyTable(line,true) end
    return copy:BuildRaw()
end
local function candidate(raw, id, index, node)
    local nextItem = new("Item"):Item(raw)
    nextItem.id = id
    local oils = slots(nextItem)
    local pos = oils[index] and oils[index].index or #nextItem.enchantModLines+1
    if oils[index] then table.remove(nextItem.enchantModLines,pos) end
    if node then
        table.insert(nextItem.enchantModLines,pos,{enchant=true,line="Allocates "..rawName(node)})
    end
    nextItem:BuildAndParseRaw()
    return nextItem
end

function A:recipe(node)
    return self.enabled and self.tree and node and self.tree.nodes[node.id] and self.tree.nodes[node.id].recipe or nil
end
local function active(self,b)
    return self.enabled and self.tree and b and b.spec and b.spec.tree==self.tree
end

local function attach(self,object,key,replacement)
    local previous=rawget(object,key)
    self.undo[#self.undo+1]=function()
        if rawget(object,key)==replacement then object[key]=previous end
    end
    object[key]=replacement
end
local function detach(self)
    for i=#self.undo,1,-1 do self.undo[i]() end
    self.undo={}
    self.tab,self.viewer,self.last=nil,nil,nil
end

local function showRecipe(self,viewer)
    local original=viewer.AddNodeName
    attach(self,viewer,"AddNodeName",function(v,tip,node,b,...)
        original(v,tip,node,b,...)
        if not active(self,b) or node.infoRecipe then return end
        if node.type=="Keystone" and not node.recipe then
            tip:AddLine(14,"^8"..L("此核心天赋无涂油配方","This keystone has no anoint recipe."))
            return
        end
        if not self.added[node.id] then return end
        tip:AddLine(15,ink(L("涂油   ","Instil   ")..recipeText(self.added[node.id])))
        if ambiguous[node.id] then
            tip:AddLine(14,"^7"..L("同名天赋  #","Same-name passive  #")..node.id)
        end
    end)
end

function A:tick(b)
    local tab=b and b.itemsTab
    local view=b and b.treeTab and b.treeTab.viewer
    if self.tab==tab and self.viewer==view and active(self,b) then return end
    if self.tab then detach(self) end
    if not active(self,b) or not view or not tab then return end
    self.tab,self.viewer=tab,view
    showRecipe(self,view)
    attach(self,view,"zhOilNames",names)
    if tab.socketViewer and tab.socketViewer~=view then showRecipe(self,tab.socketViewer) end
    local oldShow, oldMake=tab.AnointDisplayItem, tab.anointItem
    attach(self,tab,"AnointDisplayItem",function(t,index)
        if not active(self,b) then return oldShow(t,index) end
        local ok,msg=self:open(b,t.displayItem,index)
        if not ok then self.app:OpenMessagePopup(L("涂油","Anoint"),msg) end
    end)
    attach(self,tab,"anointItem",function(t,node)
        if not active(self,b) then return oldMake(t,node) end
        return candidate(snapshot(t.displayItem),t.displayItem.id,t.anointEnchantSlot or 1,node)
    end)
    for i=1,4 do
        local button=tab.controls["displayItemAnoint"..(i>1 and i or "")]
        if button then
            local suffix=i>1 and " "..i or ""
            attach(self,button,"label",function() return L("涂油","Anoint")..suffix.."..." end)
            if i>1 then
                local oldShown=button.shown
                attach(self,button,"shown",function()
                    return oldShown() and #slots(tab.displayItem)>=i-1
                end)
            end
        end
    end
    view.searchStrCached=nil
    if view.tooltip then view.tooltip:Clear() end
end

function A:setEnabled(on)
    if self.enabled==on then return end
    self.enabled=on
    local tree=self.tree
    if not tree then return end
    if on then
        for id,r in pairs(recipes) do
            local n=tree.nodes[id]
            if n and not n.recipe and not n.infoRecipe then
                self.added[id]=r
                n.recipe=r -- also restores native oil: searches
            end
        end
    else
        if self.viewer then
            self.viewer.searchStrCached=nil
            if self.viewer.tooltip then self.viewer.tooltip:Clear() end
        end
        detach(self)
        for id,r in pairs(self.added) do
            if tree.nodes[id].recipe==r then tree.nodes[id].recipe=nil end
        end
        self.added={}
    end
    local b=self.app.mode=="BUILD" and self.app.modes.BUILD
    if b and b.spec and b.spec.tree==tree then
        if on then self:tick(b) end
        b.buildFlag=true
    end
end

-- This is a reader for saved item lines, independent of the editor's F8
-- switch. Never change the meaning of existing names or grant new stats.
function A.compat(app)
    local tree=latestTreeVersion=="1_0" and app.tree and app.tree["1_0"]
    if not tree or tree.treeVersion~="1_0" then return end
    local function register(id,name)
        local n=tree.nodes[id]
        if n and n.type=="Notable" and not n.ascendancyName and n.dn==name then
            local key=rawName(n):lower()
            if not tree.notableMap[key] then tree.notableMap[key]=n end
        end
    end
    for id,dn in pairs(ambiguous) do register(id,dn) end
    register(37742,"Shuriken ")
    register(46683,"Inherited Strength ")
    return tree
end

function A.install(app)
    local self=setmetatable({app=app,tree=A.compat(app),added={},undo={}},A)
    self:setEnabled(true)
    return self
end

-- Local, per-popup search index. Never rewrite node names, stats, measuredPower
-- or the original lists used by the tree's power report.
local function matches(db,node)
    local recipe=node.recipe
    if not recipe or #recipe<1 then return false end
    for _,key in ipairs(recipe) do
        if not db.emotionsAvailable[key] then return false end
    end
    for index,oil in ipairs(db.oils) do
        if index~=db.slot and oil.name==rawName(node) then return false end
    end
    local search=db.controls.search.buf:lower()
    if not search:find("%S") then return true end
    local id=node.id
    local row=db.searchIndex[id]
    if not row then
        local stats={}
        for _,line in ipairs(node.sd or {}) do
            stats[#stats+1]=line
            stats[#stats+1]=ZhCN.translate(line)
        end
        local oil={}
        for _,key in ipairs(recipe) do
            oil[#oil+1]=key
            oil[#oil+1]=names[key] or key
        end
        local full=(rawName(node).." "..ZhCN.translate(node.dn).." "..id):lower()
        local mods=table.concat(stats," "):lower()
        local mats=table.concat(oil," "):lower()
        row={full.." "..mods.." "..mats,full,mods,mats}
        db.searchIndex[id]=row
    end
    local text=row[db.controls.searchMode.selIndex] or row[1]
    for word in search:gmatch("%S+") do
        if not text:find(word,1,true) then return false end
    end
    return true
end

local function result(db,node,full)
    local item=node and candidate(db.raw,db.source.id,db.slot,node) or db.source
    local calc=db.itemsTab.build.calcsTab:GetMiscCalculator()
    return calc({repSlotName=db.itemSlot,repItem=item},full)
end
-- Reuse a single item's comparisons across filters and reopening. The native
-- calculator is recreated on every output rebuild (gear, skills, config,
-- passives, weapon set, enabled rules). Never retain live output objects.
local function bindCache(db)
    local b=db.itemsTab.build
    local calc,base=b.calcsTab:GetMiscCalculator()
    local previous=db.owner.last
    local flags={}
    for i,entry in ipairs(db.owner.app.pluginManager.entries) do
        flags[i]=entry.on and not entry.failed and "1" or "0"
    end
    local key=table.concat(flags).."/"..table.concat({b.outputRevision,b.mainSocketGroup or 0,
        b.configTab.activeConfigSetId,b.itemsTab.activeItemSetId,b.itemsTab.activeItemSet.weaponSet or 1,
        db.source.id or 0,db.itemSlot,db.slot},"/")
    if not previous or previous.key~=key or previous.calc~=calc or previous.spec~=b.spec
            or previous.raw~=db.raw or b.buildFlag then
        previous={key=key,calc=calc,spec=b.spec,raw=db.raw,cache={}}
        db.owner.last=previous
    end
    db.revision,db.cache=b.outputRevision,previous.cache
    -- With no participating skill Full DPS falls back to Combined DPS.
    db.full=db.sortDetail.stat=="FullDPS" and base.FullDPS~=nil
end
local function change(db,node)
    local selection=db.sortDetail
    local full=db.full
    local cache=db.cache[full]
    if not cache then cache={} db.cache[full]=cache end
    local function read(n)
        local key=n and n.id or 0
        if not cache[key] then
            local output=result(db,n,full)
            local values={}
            for _,row in ipairs(data.powerStatList) do
                if row.stat and not row.ignoreForItems then
                    values[row.stat]=data.powerStatList.GetFromOutput(output,row)
                end
            end
            cache[key]=values
        end
        return cache[key][selection.stat]
    end
    local before,after=read(nil),read(node)
    local delta=before==after and 0 or after-before
    if delta==delta then return delta end
end

local function listBuilder(db)
    bindCache(db)
    db.gain,db.errors={},0
    db.selValue,db.selIndex=nil,nil
    db.controls.scrollBarV:SetOffset(0)
    local list={}
    local start=GetTime()
    for _,node in pairs(db.db) do
        if matches(db,node) then list[#list+1]=node end
        if GetTime()-start>=18 then
            db.defaultText=L("正在筛选…","Filtering...")
            coroutine.yield()
            start=GetTime()
        end
    end
    local stat=db.sortDetail.stat
    if stat then
        local sets=db.cache[db.full]
        for i,node in ipairs(list) do
            local calculated=sets and sets[node.id]
            local ok,v=pcall(change,db,node)
            if ok and v then db.gain[node.id]=v else db.errors=db.errors+1 end
            if GetTime()-start>=18 or not calculated and i%8==0 then
                db.defaultText=L("按当前装备试算中  ","Comparing anoints  ")..i.." / "..#list
                    ..string.format("  (%d%%)",math.floor(100*i/#list))
                    ..L("   ·   Esc 可中断，重新打开可继续","   ·   Esc to pause. Reopen to resume.")
                coroutine.yield()
                start=GetTime()
            end
        end
    end
    table.sort(list,function(a,b)
        local x,y=db.gain[a.id],db.gain[b.id]
        if x~=y then return x~=nil and (y==nil or x>y) end
        if a.dn~=b.dn then return a.dn<b.dn end
        return a.id<b.id
    end)
    db.list=list
    db.defaultText=L("没有匹配的天赋，请检查搜索和材料筛选。","No matching passives. Check search and materials.")
end

local function deltaText(value)
    if not value then return "^8—" end
    if value==0 then return "^8±0" end
    local magnitude=math.abs(value)
    local amount=magnitude==math.huge and "∞" or
        (magnitude<0.01 and string.format("%.3g",magnitude) or string.format("%.2f",magnitude):gsub("%.?0+$",""))
    return (value>0 and "^2+" or "^1−")..amount
end
local function rowValue(db,column,_,node)
    if column==1 then return colorCodes.ENCHANTED..label(rawName(node)) end
    if column==2 then return ink(recipeText(node.recipe)) end
    if db.sortDetail.stat then return deltaText(db.gain[node.id]) end
    return "^8#"..node.id
end
local function preview(db,tip,node)
    local b=db.itemsTab.build
    if node and b.spec.allocNodes[node.id] then
        tip:AddLine(14,ink(L("树上已分配。同组不会重复获得，替换会失去旧涂油。",
            "Already allocated. No double benefit. Replacing it may lose the old anoint.")))
    end
    local calc=b.calcsTab:GetMiscCalculator()
    local after=candidate(db.raw,db.source.id,db.slot,node)
    local a=calc({repSlotName=db.itemSlot,repItem=db.source})
    local c=calc({repSlotName=db.itemSlot,repItem=after})
    local num=b:AddStatComparesToTooltip(tip,a,c,L("^7相对当前装备的变化","^7Changes to current item"))
    if num==0 then tip:AddLine(14,L("^7当前配置下数值不变。","^7No stat change in this configuration.")) end
end
local function tooltip(db,tip,_,node)
    if db.controls.sort.dropped or db.controls.searchMode.dropped or db.oilSlot.dropped then tip:Clear() return end
    if not tip:CheckForUpdate(node,db.source,db.slot,db.revision) then return end
    db.itemsTab.socketViewer:AddNodeName(tip,node,db.itemsTab.build)
    for i,line in ipairs(node.sd or {}) do
        local mod=node.mods and node.mods[i]
        local valid=mod and mod.list and not mod.extra
        tip:AddLine(16,(valid and colorCodes.MAGIC or colorCodes.UNSUPPORTED)..tr(line))
    end
    if node.id==11184 then tip:AddLine(14,L("^7启用后还需在天赋树中装入珠宝。","^7Insert a jewel after enabling this socket.")) end
    tip:AddSeparator(14)
    if not pcall(preview,db,tip,node) then tip:AddLine(14,L("^1当前选项无法试算。","^1Cannot calculate this option.")) end
end

local function controlLayout(db,w)
    local c=db.controls
    db.rowHeight=19
    db.colList={{width=math.floor(w*.37)},{width=math.floor(w*.39)},{width=w-math.floor(w*.37)-math.floor(w*.39)-20}}
    db.zhCraft=true
    db.gain,db.errors,db.cache,db.searchIndex={},0,{},{}
    db.DoesNotableMatchFilters=matches
    db.GetRowValue,db.AddValueTooltip=rowValue,tooltip
    db.OnSelCopy=function(_,_,node) Copy(node.dn) end
    db.ListBuilder=function(self)
        local ok,err=pcall(listBuilder,self)
        if not ok then
            self.list={}
            self.defaultText=L("^1本次排序失败，请更换指标重试。","^1Sorting failed. Try another metric.")
            if launch.devMode then error(err) end
        end
    end
    local buildOrder=db.BuildSortOrder
    db.BuildSortOrder=function(self)
        buildOrder(self)
        for _,r in ipairs(self.sortDropList) do
            local name=r.label:gsub("^Sort by ","")
            r.label=L("排序  ","Sort by ")..tr(name)
        end
    end
    db:SetSortMode("Name")
    local function move(ctl,x,y,width,height)
        ctl:SetAnchor("TOPLEFT",db,"TOPLEFT",x,y)
        ctl.width,ctl.height=width,height
    end
    move(c.sort,0,-115,math.floor(w*.40),21)
    move(c.search,math.floor(w*.40)+6,-115,w-math.floor(w*.40)-114,21)
    c.search.prompt=L("搜索","Search")
    move(c.searchMode,w-102,-115,102,21)
    c.searchMode.list=ZhCN.active and {"全部","天赋名称","天赋效果","涂油材料"} or {"Anywhere","Names","Modifiers","Materials"}
    c.emotionLabel.shown=false
    local gap=math.floor(w/7)
    for i,key in ipairs(materials) do
        local check=c["emotionCheckbox"..key]
        move(check,((i-1)%7)*gap,-84+math.floor((i-1)/7)*25,18,18)
        check.label,check.labelRight=L(names[key],key),true
        check.labelWidth=gap-22
        check.tooltipText=names[key].." / "..key..L("\n取消勾选可排除需要该材料的天赋。","\nUncheck to exclude recipes requiring this material.")
    end
    c.reset=new("ButtonControl"):ButtonControl({"TOPLEFT",db,"TOPLEFT"},{6*gap,-59,gap-4,19},L("材料全选","All"),function()
        for _,key in ipairs(materials) do
            db.emotionsAvailable[key]=true
            c["emotionCheckbox"..key].state=true
        end
        db.listBuildFlag=true
    end)
    c.headerName=new("LabelControl"):LabelControl({"TOPLEFT",db,"TOPLEFT"},{3,-23,0,15},function()
        return ink(L("可涂油天赋  ","Passives  ")..#db.list)
    end)
    c.headerRecipe=new("LabelControl"):LabelControl({"TOPLEFT",db,"TOPLEFT"},{db.colList[1].width+3,-23,0,15},
        ink(L("配方  ·  按顺序使用","Recipe in order")))
    c.headerEffect=new("LabelControl"):LabelControl({"TOPLEFT",db,"TOPLEFT"},{db.colList[1].width+db.colList[2].width+3,-23,0,15},function()
        return ink(db.sortDetail.stat and L("相对当前增益","Gain vs current") or L("天赋编号","Node ID"))
    end)
end

function A:open(b,item,index)
    if not active(self,b) or not b.itemsTab then return nil,L("此天赋树不支持涂油。","Unsupported passive tree.") end
    self:tick(b)
    local tab=b.itemsTab
    local slot=tab.slots.Amulet
    item=item or (slot and tab.items[slot.selItemId])
    if not (item and item.base and (item.base.type=="Amulet" or item.canBeAnointed)) then
        return nil,L("请先装备项链，或在物品页打开可涂油的装备。","Equip an amulet or edit an anointable item first.")
    end
    if item.mirrored or item.corrupted then
        return nil,L("镜像或腐化物品不能直接修改涂油。","Cannot directly change a mirrored or corrupted item.")
    end
    if tab.displayItem and tab.displayItem~=item then
        return nil,L("物品页有其他编辑。请先保存或取消，再打开涂油。","Save or cancel your other item edit first.")
    end
    local draft=tab.displayItem==item or not item.id or tab.items[item.id]~=item
    local oils=slots(item)
    local available=math.min(capacity(item),#oils+1)
    index=index or 1
    if index<1 or index>available then return nil,L("此涂油槽尚不可用。","This anoint slot is unavailable.") end

    local app=self.app
    local w=math.min(760,math.max(580,(app.screenW or 800)-32))
    local h=math.min(585,math.max(376,(app.screenH or 640)-65))
    local controls={}
    local tl={"TOPLEFT",nil,"TOPLEFT"}
    -- Native control adds its own 96px header. Our two filter rows use
    -- 115px, leaving an 8px gap below the slot selector / quick sorts.
    local db=new("NotableDBControl"):NotableDBControl(tl,{12,71,w-24,h-140},tab,b.spec.tree.nodes,"ANOINT")
    db.itemSlot=item:GetPrimarySlot()
    db.owner=self
    db.raw,db.source,db.oils,db.slot=snapshot(item),item,oils,index
    controls.notableDB=db
    controlLayout(db,w-24)
    local slotList={}
    for i=1,available do
        slotList[i]=L("涂油 ","Anoint ")..i.."   "..(oils[i] and label(oils[i].name) or L("空位","Empty"))
    end
    controls.oilSlot=new("DropDownControl"):DropDownControl(tl,{12,22,w-383,22},slotList,function(i)
        db.slot=i
        db.cache,db.listBuildFlag={},true
        db.tooltip:Clear()
    end)
    controls.oilSlot.selIndex=index
    db.oilSlot=controls.oilSlot
    for i,row in ipairs({{"TotalDPS",L("命中 DPS","Hit DPS")},{"CombinedDPS",L("综合 DPS","Combined DPS")},{"TotalEHP",L("有效生命池","Effective HP")}}) do
        controls[row[1]]=new("ButtonControl"):ButtonControl(tl,{w-365+(i-1)*119,22,115,22},row[2],function()
            db:SetSortMode(row[1])
        end)
    end
    local function ready()
        return active(self,b) and tab==b.itemsTab and not db.listBuildFlag and not db.listBuilder
    end
    local function submit(node)
        if not ready() or not node and not oils[db.slot] then return end
        if tab.displayItem and tab.displayItem~=item or not draft and tab.items[item.id]~=item or snapshot(item)~=db.raw then
            app:OpenMessagePopup(L("涂油","Anoint"),L("装备已变化，请重新打开。","The item changed. Reopen the dialog."))
            return
        end
        local ok,updated=pcall(candidate,db.raw,item.id,db.slot,node)
        if not ok or not updated or updated.base~=item.base then
            app:OpenMessagePopup(L("涂油","Anoint"),L("无法生成涂油，装备未修改。","Cannot apply anoint. No changes made."))
            return
        end
        app:ClosePopup()
        b.viewMode="ITEMS"
        tab:SetDisplayItem(updated)
        if not draft then tab:AddDisplayItem(true) end
    end
    controls.status=new("LabelControl"):LabelControl(tl,{14,h-61,0,15},function()
        if db.errors>0 then return "^1"..db.errors..L(" 项试算失败，已标记。"," comparisons failed.") end
        if db.selValue and ambiguous[db.selValue.id] then
            return ink(L("同名天赋会保留编号。原版或旧插件包可能忽略此条涂油。",
                "Same-name node ID retained. Older clients may ignore this anoint."))
        end
        if oils[db.slot] and oldAmbiguous(oils[db.slot].name) then
            return ink(L("旧涂油有同名天赋。请核对配方和效果，再选择正确编号。","Legacy name is ambiguous. Check recipe and effect."))
        end
        if draft then return L("^7确定后返回物品编辑区，点「保存」或「添加到流派」生效。","^7After applying, save or add the edited item to the build.") end
        return L("^7对比当前物品。保存后可在物品页按 Ctrl+Z 撤销。","^7Compare to current item. Use Ctrl+Z in Items to undo.")
    end)
    controls.remove=new("ButtonControl"):ButtonControl(tl,{12,h-34,115,23},L("移除此涂油","Remove"),function() submit(nil) end)
    controls.remove.enabled=function() return ready() and oils[db.slot]~=nil end
    controls.save=new("ButtonControl"):ButtonControl(tl,{136,h-34,w-270,23},function()
        local node=db.selValue
        return (draft and L("应用到编辑区","Apply to editor") or L("保存涂油","Save anoint"))..(node and "   "..label(rawName(node)) or "")
    end,function() if db.selValue then submit(db.selValue) end end)
    controls.save.enabled=function()
        return ready() and db.selValue~=nil and (not oils[db.slot] or oils[db.slot].name~=rawName(db.selValue))
    end
    controls.close=new("ButtonControl"):ButtonControl(tl,{w-125,h-34,113,23},L("取消","Cancel"),function() app:ClosePopup() end)
    app.pluginManager:popup("equipment-craft",w,h,L("装备涂油","Anoint item"),controls,nil,nil,"close")
    return true
end

return A
