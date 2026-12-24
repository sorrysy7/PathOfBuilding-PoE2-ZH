-- 1.7.0 allows new signed modules under CalcFixes. This plugin has its own
-- lifetime; neither calculation fixes nor the gear advisor is required.
local Anoint = LoadModule("Adapter/CalcFixes/CraftAnoint")
local Augments = LoadModule("Adapter/CalcFixes/CraftAugments")
local Bench = LoadModule("Adapter/CalcFixes/CraftBench")
local Regalia = LoadModule("Adapter/CalcFixes/CraftRegalia")
local P = {id="equipment-craft"}
local function L(zh,en) return ZhCN.active and zh or en end
local function title() return L("涂油与增幅器","Anoints & augments") end
local function tr(s) return ZhCN.active and ZhCN.translate(s) or s end
local function current(self)
    local b=self.app.mode=="BUILD" and self.app.modes.BUILD
    return b and b.spec and b.itemsTab and b.itemsTab.activeItemSet and b or nil
end

local function detach(self)
    if self.tab then
        self.tab.controls.zhCraft=nil
        -- The BUILD object can be reused by the next build.
        Augments.uninstall({itemsTab=self.tab})
        self.tab=nil
    end
    self.bench=nil
end
function P:init(app,manager)
    self.app,self.manager=app,manager
    self.restoreRegalia=Regalia.install()
    self.oils=Anoint.install(app)
    self:tick()
end
function P:shutdown()
    local b=current(self)
    detach(self)
    if self.restoreRegalia then
        self.restoreRegalia()
        self.restoreRegalia=nil
        if b then
            for _,item in pairs(b.itemsTab.items) do
                if Regalia.is(item) then item:BuildModList() b.buildFlag=true end
            end
        end
    end
    if self.oils then self.oils:setEnabled(false) end
end

function P:tick()
    local b=current(self)
    local tab=b and b.itemsTab
    if self.tab~=tab then
        detach(self)
        if tab then
            self.tab=tab
            for _,item in pairs(tab.items) do
                if Regalia.is(item) then item:BuildModList() b.buildFlag=true end
            end
            local c=tab.controls
            -- The unused space left of the price button is visible even
            -- on a small window, with or without an open item editor.
            c.zhCraft=new("ButtonControl"):ButtonControl({"RIGHT",c.priceDisplayItem,"LEFT"},
                {-6,0,116,20},title,self.manager:guard(self.id,function() self.manager:open(self.id) end))
            c.zhCraft.tooltipText=function()
                return L("给项链涂油，查看已装备物品的孔位、增幅器和替换效果。",
                         "Anoint an amulet or compare augments in equipped gear.")
            end
        end
    end
    if tab then Augments.install(b) end
    self.oils:tick(b)
    if self.bench then
        if self.app.popups[1]==self.bench.dialog then self.bench:step()
        elseif not isValueInArray(self.app.popups,self.bench.dialog) then self.bench=nil end
    end
end

local function itemName(item)
    return (item.title and item.title~="" and item.title) or item.name or item.baseName or item.base.name
end
local function compact(s,w)
    s=StripEscapes(s):gsub("[\r\n]"," ")
    if DrawStringWidth(16,"VAR",s)<=w then return s end
    local str=""
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if DrawStringWidth(16,"VAR",str..ch.."...")>w then break end
        str=str..ch
    end
    return str.."..."
end
local slots={
    {"Amulet","项链"},{"Weapon 1","主手"},{"Weapon 2","副手"},{"Helmet","头盔"},
    {"Body Armour","胸甲"},{"Gloves","手套"},{"Boots","鞋子"},
}
local sets={""," Swap"," Set 3"}
local function makeLabel(x,y,s,h)
    return new("LabelControl"):LabelControl({"TOPLEFT",nil,"TOPLEFT"},{x,y,0,h or 16},s)
end
local function makeButton(x,y,w,s,fn)
    return new("ButtonControl"):ButtonControl({"TOPLEFT",nil,"TOPLEFT"},{x,y,w,24},s,fn)
end

local function info(tab,item,oil)
    if not item then return "^8"..L("未装备","Not equipped") end
    if oil then
        local granted=tab:getAnoint(item)
        return granted[1] and "^x81DDAF"..compact(tr(granted[1])..(#granted>1 and " +"..(#granted-1) or ""),208)
            or "^8"..L("未涂油","No anoint")
    end
    local count=item.itemSocketCount or 0
    if Augments.capacity(item)<1 then return "^8"..L("无可用孔位","No sockets available") end
    local used=0
    for i=1,count do if item.runes[i] and item.runes[i]~="None" then used=used+1 end end
    return "^7"..L("孔位 ","Sockets ")..count.." / "..Augments.capacity(item).."     ^x81DDAF"..L("已镶嵌 ","Filled ")..used
end

function P:open()
    local b=current(self)
    if not b or not b.calcsTab or not b.calcsTab.mainEnv then
        return self.app:OpenMessagePopup(title(),L("请先打开一个流派。","Open a build first."))
    end
    self:tick()
    local tab=b.itemsTab
    local set=tab.activeItemSet.weaponSet or 1
    local c={}
    local function close() self.app:ClosePopup() end
    local function alert(msg) self.app:OpenMessagePopup(title(),msg) end
    local function openSlot(oil,item,key,name)
        close()
        if tab.displayItem and (tab.displayItem==item or (tab.displayItem.id and tab.displayItem.id==item.id)) then
            return alert(L("这件物品正在编辑，请先保存或取消编辑。","Save or cancel the open editor for this item first."))
        end
        if oil then
            if tab.displayItem then return alert(L("请先保存或取消正在编辑的物品，再给已装备的项链涂油。","Finish editing the open item first.")) end
            local ok,msg=self.oils:open(b)
            if not ok then alert(msg or L("此项链无法涂油。","Cannot anoint this amulet.")) end
        else
            self.bench=Bench.new(self,b,item,key,name,Augments)
        end
    end
    local setName=({"I","II","III"})[set] or tostring(set)
    c.head=makeLabel(21,32,"^xE5C484"..L("当前装备    ·    武器组 ","Equipped gear    ·    Set ")..setName,19)
    c.hint=makeLabel(21,62,"^8"..L("天赋树悬停查看涂油配方。选中部位可预览替换，确认后才应用。",
        "Hover a passive for its recipe. Changes are previews until applied."))
    c.slot=makeLabel(21,100,"^xE5C484"..L("部位","Slot"))
    c.item=makeLabel(137,100,"^xE5C484"..L("当前物品","Item"))
    c.edit=makeLabel(427,100,"^xE5C484"..L("涂油 / 增幅器","Anoint / sockets"))
    for i,s in ipairs(slots) do
        local oil=i==1
        local key=s[1]..(s[1]:find("^Weapon") and sets[set] or "")
        local slot=tab.slots[key]
        local item=slot and tab.items[slot.selItemId]
        local y=136+(i-1)*39
        local name=L(s[2],s[1])
        c["slot"..i]=makeLabel(21,y,"^7"..name)
        c["item"..i]=makeLabel(137,y,item and "^7"..compact(tr(itemName(item)),272) or "^8-")
        c["status"..i]=makeLabel(427,y,info(tab,item,oil))
        local btn=makeButton(655,y-4,105,oil and L("涂油排序","Anoint") or L("镶嵌","Augments"),
            function() openSlot(oil,item,key,name) end)
        c["slotEdit"..i]=btn
        btn.enabled=not not (item and (oil or Augments.capacity(item)>0))
        if item then
            btn.tooltipFunc=function(tip)
                tip:Clear()
                tab:AddItemTooltip(tip,item,slot,nil,450)
            end
        end
    end
    c.note=makeLabel(21,418,"^8"..L("也可双击物品列表中的装备，在原版编辑区操作。","Double-click an item in the list to use the original editor."))
    c.undo=makeLabel(21,448,"^8"..L("物品页按 Ctrl + Z 可撤销。请保存流派以保留修改。","Ctrl + Z on Items undoes a change. Save the build to keep it."),15)
    c.close=makeButton(655,438,105,L("关闭","Close"),close)
    return self.manager:popup(self.id,782,483,title,c,nil,nil,"close")
end
return P
