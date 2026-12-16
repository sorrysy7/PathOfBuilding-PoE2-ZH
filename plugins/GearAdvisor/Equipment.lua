-- The one explicit edit made by the advisor. Add an independent native Item
-- to the live build, never to the simulation or the original item database.
local Equipment = {}

function Equipment.clone(item)
    -- Recreate stock uniques exactly as the library loaded them. Flattening
    -- grouped variants through BuildRaw can rearrange their active modifiers.
    if main.uniqueDB.list[item.name]==item then
        local stock=new("Item"):Item(item.raw,"UNIQUE",true)
        itemLib.addRuneforgingBaseVariants(stock)
        if stock.base==item.base and stock.quality==item.quality and stock.variant==item.variant
                and stock.selectedVersion==item.selectedVersion and stock.selectedBase==item.selectedBase then
            return stock
        end
    end
    -- BuildRaw includes the selected variant and rolled affixes. It may update
    -- rune display scalars, so serialize a private copy of those lines.
    local source=setmetatable(copyTable(item,true),getmetatable(item))
    if source.Object==item then source.Object=source end
    source.runeModLines={}
    for i,line in ipairs(item.runeModLines or {}) do
        source.runeModLines[i]=copyTable(line,true)
    end
    local copy=new("Item"):Item(source:BuildRaw())
    if not copy.base or copy.base.id~=item.base.id or copy.rarity~=item.rarity then return end
    copy.id=nil
    return copy
end

function Equipment.add(build,item)
    local tab=build.itemsTab
    local list=tab.controls.itemList
    local ok,copy=pcall(Equipment.clone,item)
    if not ok or not copy then return end

    -- Like the Items tab's drag-to-list operation, without normalising quality
    -- or replacing a display item that is still being edited.
    tab:AddItem(copy,true)
    tab:PopulateSlots()
    tab:AddUndoState()
    list:UpdateList()
    local index=isValueInArray(list.list,copy.id)
    if not index then
        list.controls.loadoutFilter.selIndex=1
        list:UpdateList()
        index=isValueInArray(list.list,copy.id)
    end
    list:SelectIndex(index)
    if not tab.selControl or not tab.displayItem then tab:SelectControl(list) end
    tab.snapHScroll="LEFT"
    tab.controls.scrollBarV:SetOffset(0)
    build.viewMode="ITEMS"
    -- As in ItemListControl:ReceiveDrag, the undo step marks the build dirty.
    -- The calculator baseline stays valid until the user actually equips it.
    return copy
end

-- Selecting a row only scrolls *inside* the list. In split view the entire
-- list may still be outside the Items viewport. Wait for its native layout.
function Equipment.reveal(tab,id)
    local list=tab.controls.itemList
    if list.selValue~=id or not tab.items[id] then return true end
    if tab.snapHScroll then return false end
    local x,y=list:GetPos()
    local w,h=list:GetSize()
    local horizontal,vertical=tab.controls.scrollBarH,tab.controls.scrollBarV
    horizontal:ScrollIntoView(x-tab.x,w)
    vertical:ScrollIntoView(y-tab.y,h)
    return true
end

return Equipment
