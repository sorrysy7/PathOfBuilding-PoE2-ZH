-- The craft popup, draft editor and saved build must all agree on the
-- difference between a native augment socket and a jewel socket.
return function(load,output,switch)
    local saved=build:SaveDB("test")
    load([=[<PathOfBuilding2>
    <Build targetVersion="0_1" className="Sorceress" level="90" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="ITEMS"/>
    <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
        <Gem nameSpec="Fireball" skillId="FireballPlayer" enabled="true" level="12" quality="10"/>
    </Skill></SkillSet></Skills>
    <Items activeItemSet="1"><Item id="1">
Rarity: NORMAL
Rusted Cuirass
Sockets: S
Rune: Iron Rune
Implicits: 0
</Item><ItemSet id="1"><Slot name="Body Armour" itemId="1"/></ItemSet></Items>
    </PathOfBuilding2>]=])
    local A=LoadModule("Adapter/CalcFixes/CraftAugments")
    local tab=build.itemsTab
    local function frame()
        runCallback("OnFrame")
        local m=main.pluginManager
        assert(not launch.promptMsg and m:enabled("equipment-craft"),m.byId["equipment-craft"].lastError)
    end
    frame()

    local function blocked(item)
        assert(not A.canCorrupt(item),item.name)
        local copy,reason=A.corrupt(build,item)
        assert(not copy and reason,item.name)
    end
    local function click(n)
        local before=tab.displayItem
        local button=assert(tab.controls.zhCorruptSocket)
        assert(A.corruptLimit(before)==n and A.canCorrupt(before),before.name)
        assert(button:IsShown() and button:IsEnabled(),before.name)
        button:Click()
        local result=tab.displayItem
        assert(result~=before and result.id==before.id and result.corrupted,result.name)
        assert(result.itemSocketCount==n and #result.sockets==n and result.runes[n]=="None")
        assert(tab.controls["displayItemRune"..n]:IsShown() and tonumber(tab.controls.displayItemSocketRuneEdit.buf)==n)
        assert(not button:IsShown() or not button:IsEnabled())
        blocked(result)
        return result
    end
    -- Exercise stock Create callbacks. Unmodified 0.26.0 starts with
    -- socketLimit (3/4), which already includes non-standard sockets.
    local function craft(base,count,jewels)
        tab:CraftItem()
        local c=assert(main.popups[1]).controls
        for i,kind in ipairs(build.data.itemBaseTypeList) do
            for j,row in ipairs(build.data.itemBaseLists[kind]) do
                -- Montante has both an ordinary and a Bejewelled base.
                if row.name==base and row.base.jewelSocketLimit==jewels then
                    c.type:SetSel(i)
                    c.base:SetSel(j)
                    c.save:Click()
                    local draft=tab.displayItem
                    assert(draft.baseName==base and draft.itemSocketCount==count and not draft.corrupted,base)
                    local result=click(count+1)
                    if jewels then
                        assert(draft.jewelSocketCount==jewels and result.jewelSocketCount==jewels,base)
                        local socketed=assert(A.change(build,result,count+1,"Iron Rune"))
                        local again=new("Item"):Item(socketed:BuildRaw())
                        assert(again.itemSocketCount==count+1 and again.jewelSocketCount==jewels and again.runes[count+1]=="Iron Rune")
                        assert(not A.canCorrupt(again))
                    end
                    assert(not draft.corrupted and draft.itemSocketCount==count)
                    tab:SetDisplayItem()
                    return
                end
            end
        end
        error("Missing craft base "..base)
    end
    craft("Rusted Greathelm",1)
    craft("Rusted Cuirass",2)
    craft("Shortsword",1)
    craft("Greatsword",2)
    craft("Runic Shortsword",2)
    craft("Kalguuran Forgehammer",3)
    craft("Basket Trap",2)
    for _,base in ipairs({"Twilight Longsword","Montante","Ornate Longsword"}) do
        craft(base,1,1)
    end

    local function normal(base,lines)
        return new("Item"):Item("Rarity: NORMAL\n"..base.."\n"..(lines or "Implicits: 0"))
    end
    local function check(item,n)
        assert(A.canCorrupt(item) and A.corruptLimit(item)==n,item.name)
        local result=assert(A.corrupt(build,item))
        assert(result.corrupted and result.itemSocketCount==n and result.base==item.base,item.name)
        blocked(result)
        return result
    end
    for _,base in ipairs({"Stocky Mitts","Splintered Tower Shield","Withered Wand","Rattling Sceptre"}) do
        check(normal(base),2)
    end
    check(normal("Rusted Greathelm","Implicits: 1\nHas 4 Augment Sockets"),5)
    local wand=assert(main.uniqueDB.list["Runeseeker's Call, Runic Fork"])
    check(wand,6)
    assert(wand.itemSocketCount==5 and not wand.corrupted)
    blocked(assert(main.uniqueDB.list["Atziri's Splendour, Sacrificial Regalia"]))
    blocked(assert(main.uniqueDB.list["Tabula Rasa, Garment"]))
    blocked(normal("Stocky Mitts","Sockets: J\nImplicits: 0"))
    blocked(normal("Rusted Greathelm","Implicits: 1\nHas no Sockets"))
    blocked(normal("Amber Amulet"))
    blocked(normal("Rusted Cuirass","Implicits: 0\nMirrored"))
    blocked(normal("Rusted Cuirass","Implicits: 0\nSanctified"))
    blocked(normal("Rusted Cuirass","Implicits: 0\nTwice Corrupted"))
    -- Opening a legacy item with a non-standard number of sockets must
    -- neither truncate it like a new draft nor grant it a second bonus.
    local legacy=normal("Rusted Cuirass","Sockets: S S S S\nImplicits: 0\nCorrupted")
    tab:SetDisplayItem(legacy)
    assert(tab.displayItem.itemSocketCount==4 and tab.controls.displayItemRune4:IsShown())
    blocked(tab.displayItem)
    local old=normal("Rusted Cuirass","Sockets: S S\nRune: Iron Rune\nRune: None\nImplicits: 0\nCorrupted")
    assert(old.corrupted and check(old,3).runes[1]=="Iron Rune")
    tab:SetDisplayItem(old)
    tab.controls.displayItemSocketRuneEdit:SetText("3",true)
    assert(tab.displayItem.corrupted and tab.displayItem.itemSocketCount==3 and old.itemSocketCount==2)
    local unknown=assert(A.clone(old))
    unknown.runes[1]="Future augment"
    assert(not A.corrupt(build,unknown) and unknown.runes[1]=="Future augment")
    local bound=assert(A.change(build,old,1,"Atziri's Soul Core of Vitality"))
    assert(check(bound,3).runes[1]=="Atziri's Soul Core of Vitality")

    -- A partially socketed item receives its full ordinary capacity plus
    -- exactly one extra. Save is the first action allowed to change the build.
    local original=tab.items[1]
    local life=build.calcsTab.mainOutput.Life
    tab:SetDisplayItem(assert(A.clone(original)))
    local draft=click(3)
    assert(draft.runes[1]=="Iron Rune" and draft.runes[2]=="None")
    assert(not A.change(build,draft,3,"Serle's Triumph"))
    local drop=tab.controls.displayItemRune3
    for i,row in ipairs(drop.list) do if row.name=="Body Rune" then drop:SetSel(i) break end end
    assert(tab.displayItem.runes[3]=="Body Rune" and tab.items[1]==original)
    assert(not original.corrupted and original.itemSocketCount==1)
    tab.controls.addDisplayItem:Click()
    frame()
    local increased=build.calcsTab.mainOutput.Life
    assert(increased>life)
    load(assert(build:SaveDB("corrupt-sockets")))
    frame()
    tab=build.itemsTab
    local loaded=tab.items[tab.slots["Body Armour"].selItemId]
    assert(loaded.corrupted and loaded.itemSocketCount==3 and loaded.runes[3]=="Body Rune")
    assert(loaded.runes[1]=="Iron Rune" and loaded.runes[2]=="None")
    assert(build.calcsTab.mainOutput.Life==increased)
    blocked(loaded)
    local cleared=assert(A.change(build,loaded,3,"None"))
    assert(cleared.corrupted and cleared.itemSocketCount==3 and cleared.runes[1]=="Iron Rune")
    tab:SetDisplayItem(cleared)
    tab.controls.addDisplayItem:Click()
    frame()
    assert(build.calcsTab.mainOutput.Life==life)
    switch(false,"equipment-craft")
    assert(not tab.controls.zhCorruptSocket)
    switch(true,"equipment-craft")
    frame()
    assert(tab.controls.zhCorruptSocket)
    load(saved)
    output("CORRUPT_SOCKETS","native craft, +1 only, fixed sockets, locked items, XML reload and removal")
end
