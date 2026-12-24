-- Runs only on the disposable headless build. No clipboard or disk saves.
return function(build)
    local equipment=LoadModule("Adapter/GearAdvisor/Equipment")
    local tab=build.itemsTab
    local list=tab.controls.itemList
    local filter=list.controls.loadoutFilter
    local source
    for _,item in pairs(main.uniqueDB.list) do
        if item.title=="The Surrender" then source=item break end
    end
    assert(source and source.base and source.base.tags.shield and source.versionList,"Missing original shield versions")
    local raw,sourceId=source.raw,source.id
    local oldMode,oldFlag,oldMod=build.viewMode,build.buildFlag,tab.modFlag
    local oldUndo,oldRedo=tab.undo,tab.redo
    local oldDraft,oldSnap,oldFocus=tab.displayItem,tab.snapHScroll,tab.selControl
    local oldFilter,oldSelection=filter.selIndex,list.selValue
    local before=assert(build:SaveDB("equipment-test"))
    local order=copyTable(tab.itemOrderList)
    local worn={}
    for name,slot in pairs(tab.slots) do worn[name]=slot.selItemId end
    local function unchanged()
        for name,id in pairs(worn) do
            assert(tab.slots[name].selItemId==id,"Unexpected equipment change in "..name)
        end
    end

    -- Keep the user's unsaved item editor separate from the item being added.
    local draft=new("Item"):Item("Rarity: RARE\nUnfinished Ring\nIron Ring\nItem Level: 40\nImplicits: 0\n+76 to maximum Life")
    local draftRaw=draft.raw
    tab:SetDisplayItem(draft)
    list:UpdateList()
    filter.selIndex=2 -- Current Loadout normally hides unused additions.
    list:UpdateList()
    tab.undo,tab.redo={},{}
    tab:ResetUndo()
    tab.modFlag=false

    local added=assert(equipment.add(build,source))
    local id=assert(added.id)
    assert(added~=source and tab.items[id]==added and #tab.itemOrderList==#order+1)
    assert(added.rarity==source.rarity and added.base==source.base and added.title==source.title)
    assert(added.quality==source.quality and added.selectedVersion==source.selectedVersion)
    assert(added.versionList~=source.versionList and #added.versionList==#source.versionList)
    assert(added.explicitModLines[1]~=source.explicitModLines[1])
    assert(tab.displayItem==draft and draft.raw==draftRaw,"Lost pending item edits")
    assert(source.raw==raw and source.id==sourceId,"Modified the unique database")
    assert(list.selValue==id and list.list[list.selIndex]==id,"New item is hidden or not selected")
    assert(tab.modFlag and #tab.undo==2,"Expected one native undo step")
    unchanged()

    tab:Undo()
    assert(not tab.items[id] and #tab.itemOrderList==#order and #tab.redo==1)
    unchanged()
    tab:Redo()
    assert(tab.items[id] and tab.items[id].selectedVersion==source.selectedVersion)
    unchanged()
    -- Use an off-hand slot allowed by the fixture's weapon configuration.
    -- The synthetic build has empty hands. Other builds can require a quiver.
    for _,name in ipairs({"Weapon 2","Weapon 2 Swap","Weapon 2 Set 3"}) do
        local slot=tab.slots[name]
        if slot and tab:IsItemValidForSlot(tab.items[id],name) then
            assert(isValueInArray(slot.items,id),"Missing copy in the slot dropdown")
            slot:SetSelItemId(id)
            assert(slot.selItemId==id and tab.activeItemSet[name].selItemId==id)
            slot:SetSelItemId(worn[name])
            break
        end
    end
    unchanged()
    tab:Undo()
    assert(not tab.items[id] and #tab.itemOrderList==#order)
    for i,itemId in ipairs(order) do assert(tab.itemOrderList[i]==itemId) end
    unchanged()

    tab.undo,tab.redo=oldUndo,oldRedo
    tab:SetDisplayItem(oldDraft)
    tab.snapHScroll=oldSnap
    tab:SelectControl(oldFocus)
    filter.selIndex,list.selValue=oldFilter,oldSelection
    list:UpdateList()
    build.viewMode,build.buildFlag,tab.modFlag=oldMode,oldFlag,oldMod
    assert(build:SaveDB("equipment-test")==before,"Undo changed the original build XML")
end
