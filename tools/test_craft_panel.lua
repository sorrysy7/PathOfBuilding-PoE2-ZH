-- The hub operates on the selected item set, not the first item of a type.
-- Exercise a complete dialog edit, with no access to a personal profile.
return function(load,output,switch)
    local saved=build:SaveDB("craft-panel")
    local originalLanguage=ZhCN.active
    ZhCN.active=true
    load([=[<PathOfBuilding2>
    <Build targetVersion="0_1" className="Sorceress" level="82" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="ITEMS"/>
    <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
        <Gem nameSpec="Fireball" skillId="FireballPlayer" enabled="true" level="12" quality="10"/>
    </Skill></SkillSet></Skills>
    <Items activeItemSet="1"><Item id="1">
Rarity: NORMAL
Rusted Cuirass
Item Level: 79
Implicits: 0
</Item><Item id="2">
Rarity: NORMAL
Amber Amulet
Item Level: 79
Implicits: 0
</Item><ItemSet id="1"><Slot name="Body Armour" itemId="1"/><Slot name="Amulet" itemId="2"/></ItemSet></Items>
    </PathOfBuilding2>]=])
    local m,id=main.pluginManager,"equipment-craft"
    local t=build.itemsTab
    local function frame()
        runCallback("OnFrame")
        assert(not launch.promptMsg and m:enabled(id),m.byId[id].lastError)
    end
    frame()
    assert(t.controls.zhCraft and not main.zhAnointCompatFailed)
    local function panel()
        t.controls.zhCraft:Click()
        frame()
        return assert(main.popups[1]).controls
    end
    local function socket()
        panel().slotEdit5:Click()
        frame()
        local s=assert(m.byId[id].instance.bench)
        assert(s.key=="Body Armour" and s.dialog==main.popups[1])
        return s,s.controls
    end
    local item=t.items[1]
    local b0=build.calcsTab.mainOutput
    local s,c=socket()
    assert(s.item.itemSocketCount==0 and not c.save:IsEnabled())
    c.add:Click()
    c.add:Click()
    assert(not c.add:IsEnabled() and s.item.itemSocketCount==2 and s.index==2)
    assert(t.items[1]==item and item.itemSocketCount==0 and s.item~=item)
    c.socket1:Click()
    local function settle()
        for i=1,500 do
            if not s:busy() then return end
            s:step()
        end
        error("augment list stalled")
    end
    s:step()
    c.TotalEHP:Click()
    assert(s.pos==1 and not c.choice1:IsEnabled())
    settle()
    assert(c.choice1:IsEnabled())
    for _,row in ipairs(s.filtered) do assert(row.out~=nil) end
    assert(#s.filtered>10)
    for i=2,#s.filtered do
        local a,b=s.filtered[i-1].out,s.filtered[i].out
        if a and b then assert(a.TotalEHP>=b.TotalEHP) end
    end
    local tip=new("Tooltip"):Tooltip()
    for _,r in ipairs(s.filtered) do s:tooltip(tip,r) end
    local f=c.zhAugmentSearch
    f:SetText("身躯符文",true)
    settle()
    local index
    for i,row in ipairs(s.filtered) do if row.name=="Body Rune" then index=i end end
    assert(index and index<=6)
    c["choice"..index]:Click()
    assert(s.item.runes[1]=="Body Rune" and s.current.Life>b0.Life)
    c.socket2:Click()
    f:SetText("iron rune",true)
    settle()
    local found
    for i,row in ipairs(s.filtered) do if row.name=="Iron Rune" then found=i end end
    assert(found and found<=6)
    c["choice"..found]:Click()
    assert(s.current.Armour>b0.Armour and s.item.runes[1]=="Body Rune")
    local previewLife,previewArmour=s.current.Life,s.current.Armour
    assert(t.items[1].itemSocketCount==0)
    c.save:Click()
    frame()
    assert(not main.popups[1] and t.slots["Body Armour"].selItemId==1)
    assert(build.calcsTab.mainOutput.Life==previewLife and build.calcsTab.mainOutput.Armour==previewArmour)
    s,c=socket()
    c.clear:Click()
    assert(s.current.Life==b0.Life and t.items[1].runes[1]=="Body Rune")
    c.close:Click()
    frame()
    assert(t.items[1].runes[1]=="Body Rune")
    t:Undo()
    build.buildFlag=true -- stock ItemsTab Ctrl+Z handler
    frame()
    assert(t.items[1].itemSocketCount==0 and build.calcsTab.mainOutput.Life==b0.Life)
    panel().slotEdit1:Click()
    frame()
    assert(main.popups[1].controls.notableDB.zhCraft)
    main.popups[1].controls.close:Click()
    frame()
    build.viewMode="TREE"
    local tree=build.treeTab
    for _,q in ipairs({"oil: Paranoia Disgust","涂油：偏执 憎恶","oil:偏执"}) do
        tree.controls.treeSearch:SetText(q,true)
        frame()
        assert(tree.viewer.searchStrResults[19125],q)
    end
    switch(false,id)
    assert(not t.controls.zhCraft and not t.zhCraftAugments)
    switch(true,id)
    frame()
    assert(t.controls.zhCraft and t.zhCraftAugments)
    ZhCN.active=originalLanguage
    load(saved)
    output("CRAFT_PANEL","socket ranking, bilingual search, independent draft, commit, cancel, undo and plugin toggling")
end
