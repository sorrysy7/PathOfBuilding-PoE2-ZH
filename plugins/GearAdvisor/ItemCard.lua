-- Reuse the Items tab's native renderer for both hover and pinned gear.
-- Each card reads the same isolated loadout that produced its advisor row.
local Card = {}
local topLeft = {"TOPLEFT",nil,"TOPLEFT"}
local function L(zh,en) return ZhCN.active and zh or en end

local function populate(tip, context, name, row, width, pinned)
    local snapshot, live = context.scratch, context.build
    local source = snapshot.itemsTab
    local slot = source.slots[name]
    local item = row and row.item or source.items[slot.selItemId]
    local showStats = not pinned and live.itemsTab.showStatDifferences
    if not tip:CheckForUpdate(snapshot, name, item, row, width, IsKeyDown("SHIFT"),
            launch.devModeAlt, main.showFlavourText, main.slotOnlyTooltips, showStats) then return false end

    -- Upstream writes the Vaal influence flag when looking up flavour text.
    -- Preserve object identity for the original "Removing" comparison, while
    -- avoiding writes to the unique database and to the shared preview.
    local display = setmetatable(copyTable(item,true),getmetatable(item))
    if display.Object==item then display.Object=display end
    local items = source.items
    if not row then
        items = setmetatable({[slot.selItemId]=display},{__index=items})
    elseif row.key:match("^target:") then
        display.title = L("目标稀有装备","Target rare")
    end
    local build = setmetatable({calcsTab=snapshot.calcsTab, spec=snapshot.spec}, {__index=live})
    -- Socket controls already belong to the evaluated snapshot. The normal
    -- Items tab synchronises UI state here, which a read-only card must skip.
    local tab = setmetatable({
        build=build, items=items, slots={[name]=slot}, showStatDifferences=showStats,
        UpdateSockets=function() end,
    },{__index=source})
    build.itemsTab = tab
    local db = row and (row.key:match("^unique:") or row.key:match("^rare:")) ~= nil
    tab:AddItemTooltip(tip,display,slot,db,width)
    return true
end

-- A recycled planner button can point to a different item after every step.
function Card.attach(button, context, name, candidate)
    button.tooltipFunc = function(tip)
        local row = candidate
        if type(row)=="function" then row=row() end
        if not context.scratch or (candidate and not row) then
            tip:Clear(true)
            return
        end
        populate(tip,context,name or row.slot,row,math.min(600,main.screenW-36),false)
    end
    return button
end

local function panel(context,name,row,x,y,width,height,scroll)
    local control = new("Control"):Control(topLeft,{x,y,width,height})
    local tip = new("Tooltip"):Tooltip()
    control.tooltip = tip
    -- Pinned cards have a shared comparison summary and no hover shortcuts.
    -- Leave the real hover tooltip, item lines and global settings untouched.
    local add = tip.AddLine
    function tip:AddLine(size,text,...)
        if text and (text:find("Tip: Press Ctrl+D",1,true) or text:find("Tip: Hold Shift",1,true)) then return end
        return add(self,size,text,...)
    end
    local viewport = {x=0,y=0,width=width,height=math.huge}
    function control:measure()
        if not populate(tip,context,name,row,width-12,true) then return self.contentHeight end
        tip.childTooltips=nil
        tip.minWidth=width-16
        local tw,th=tip:GetDynamicSize(viewport)
        self.contentHeight=th
        self.left=math.max(0,math.floor((width-tw+12)/2))
        return th
    end
    function control:Draw()
        local px,py=self:GetPos()
        -- Keep headers, separators and the native modifier styling together.
        -- Only this viewport scrolls. Never leak clipping to the rest of PoB.
        SetViewport(px,py,width,self.height)
        local ok,err=pcall(tip.Draw,tip,self.left,-math.min(scroll.offset,math.max(0,self.contentHeight-self.height)),nil,nil,viewport)
        SetViewport()
        if not ok then error(err) end
    end
    return control
end

-- The advisor supplies its own header (scores / deltas) and action buttons.
-- Two cards share a scrollbar, so a long item never overlaps those controls.
function Card.open(owner,context,name,row,title,controls,width,top,actions)
    local current=context.scratch.itemsTab
    if context.scratch.calcsTab.mainOutput.SquireActive then
        title=title..L(" · 侍从预估伤害 / 骑士生存"," · Est. Squire DPS / Knight EHP")
    end
    local paired=row and current.items[current.slots[name].selItemId]~=nil
    local column=paired and math.floor((width-66)/2) or math.min(width-52,592)
    local left=paired and 16 or math.floor((width-column-18)/2)
    local y=top+24
    local height=math.max(130,math.min(560,owner.app.screenH-y-105))
    local scroll=new("ScrollBarControl"):ScrollBarControl(topLeft,{width-29,y,16,height},48,"VERTICAL",true)
    controls.scrollBar=scroll
    local cards={}
    local function add(key,x,candidate,label)
        local c=panel(context,name,candidate,x,y,column,height,scroll)
        controls[key]=c
        controls[key.."Label"]=new("LabelControl"):LabelControl(topLeft,{x+2,top,0,16},"^xE5C484"..label)
        cards[#cards+1]=c
    end
    if paired then add("currentCard",left,nil,L("当前装备","Equipped")) end
    add("itemCard",paired and left+column+14 or left,row,
        row and L("候选装备","Candidate") or L("当前装备","Equipped"))
    local function update()
        local maxHeight=0
        for _,c in ipairs(cards) do maxHeight=math.max(maxHeight,c:measure()) end
        scroll:SetContentDimension(maxHeight,height)
    end
    update()
    height=math.min(height,scroll.conDim)
    scroll.height=height
    for _,c in ipairs(cards) do c.height=height end
    local bottom=y+height+10
    if actions then actions(controls,bottom) end
    controls.close=owner:button(width-160,bottom,140,L("返回","Back"),function() owner.app:ClosePopup() end)
    return owner.manager:popup("gear-advisor",width,bottom+44,title,controls,nil,nil,"close",update)
end

return Card
