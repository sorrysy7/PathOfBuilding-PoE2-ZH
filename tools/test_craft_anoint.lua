-- In the isolated Mac runner, use an ordinary synthetic amulet and native
-- item/parser/calculator/UI/undo. No saves, credentials or live build needed.
return function(load,output,switch)
    local fixture=[=[<PathOfBuilding2>
        <Build targetVersion="0_1" className="Sorceress" level="60" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
        <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
            <Gem nameSpec="Fireball" skillId="FireballPlayer" enabled="true" level="12" quality="10"/>
        </Skill></SkillSet></Skills>
    </PathOfBuilding2>]=]
    load(fixture)
    local id="equipment-craft"
    local controller=assert(main.pluginManager.byId[id].instance.oils)
    local function frame()
        runCallback("OnFrame")
        assert(not launch.promptMsg)
    end
    local tab=build.itemsTab
    assert(not controller:open(build) and not main.popups[1])
    local item=new("Item"):Item("Rarity: RARE\nSample Charm\nGold Amulet\nImplicits: 1\n+16 to maximum Life\n+25 to maximum Mana")
    tab:AddItem(item)
    tab:PopulateSlots()
    tab:AddUndoState()
    build.buildFlag=true
    frame()
    local function closeEnough(a,b)
        assert(math.abs(a-b)<1e-5*math.max(1,math.abs(b)),tostring(a).." ~= "..tostring(b))
    end
    local function contains(tip,s)
        for _,l in ipairs(tip.lines) do if l.text and l.text:find(s,1,true) then return true end end
    end
    local p,c,db
    local function render(new)
        if new then
            p=assert(main.popups[1])
            c=p.controls
            db=assert(c.notableDB)
            assert(db.zhCraft)
        end
        for n=1,2000 do
            p:Draw({x=0,y=0,width=1600,height=960})
            if not db.listBuildFlag and not db.listBuilder then
                assert(db.errors==0)
                return n
            end
        end
        error("Anoint sorting did not finish")
    end
    local function choose(key)
        assert(db:SelectIndex(assert(isValueInArray(db.list,db.db[key]))))
        assert(c.save:IsEnabled())
        c.save:Click()
        assert(not main.popups[1])
    end
    local function viewTip(key)
        local tip=new("Tooltip"):Tooltip()
        build.treeTab.viewer:AddNodeName(tip,build.spec.nodes[key],build)
        return tip
    end
    local prev=ZhCN.active
    ZhCN.active=true
    assert(contains(viewTip(19125),"偏执 + 偏执 + 憎恶") and contains(viewTip(11184),"涂油"))
    assert(not contains(viewTip(48549),"涂油")) -- hidden hub is not a recipe
    local keystone
    for key,n in pairs(build.spec.nodes) do
        if n.type=="Keystone" and not n.ascendancyName then
            assert(not controller:recipe(n))
            keystone=key
        end
    end
    assert(keystone and contains(viewTip(keystone),"此核心天赋无涂油配方"))
    ZhCN.active=false
    assert(contains(viewTip(19125),"Paranoia + Paranoia + Disgust"))
    assert(contains(viewTip(keystone),"This keystone has no anoint recipe."))
    ZhCN.active=true
    local before=assert(build:SaveDB("code"))
    local dmg,def=build.calcsTab.mainOutput.TotalDPS,build.calcsTab.mainOutput.TotalEHP
    assert(controller:open(build))
    render(true)
    assert(#db.list==963 and #db.sortDropList==96)
    local _,topY=c.oilSlot:GetPos()
    local _,sortY=db.controls.sort:GetPos()
    assert(topY+c.oilSlot.height<sortY, "Anoint selectors overlap")
    local all=copyTable(db.list,true)
    local seen={}
    for _,node in ipairs(all) do
        local r=controller:recipe(node)
        assert(#r==3 and not seen[table.concat(r,",")])
        seen[table.concat(r,",")]=true
        assert(not node.ascendancyName and (node.type=="Notable" or node.id==11184 or node.id==57617))
    end
    assert(db.db[11184].type=="Socket")
    assert(db.db[57617].type=="Normal" and build.spec.tree.notableMap["shapeshifted damage"].id==57617)
    local tip=new("Tooltip"):Tooltip()
    db:AddValueTooltip(tip,1,db.db[19125])
    assert(contains(tip,"涂油") and contains(tip,"25%") and contains(tip,"当前装备"))
    db.controls.search:SetText("强力咒语 Paranoia",true)
    render()
    assert(#db.list==1 and db.list[1].id==19125)
    db.controls.emotionCheckboxParanoia.changeFunc(false)
    render()
    assert(#db.list==0)
    db.controls.reset:Click()
    db.controls.searchMode:SetSel(4)
    db.controls.search:SetText("偏执",true)
    render()
    assert(#db.list>1 and #db.list<963)
    db.controls.searchMode:SetSel(1)
    db.controls.search:SetText("",true)
    c.TotalDPS:Click()
    p:Draw({x=0,y=0,width=1600,height=960})
    assert(db.listBuilder and not c.save:IsEnabled())
    p:ProcessInput({{type="KeyDown",key="ESCAPE"}},{x=0,y=0,width=1600,height=960})
    assert(not main.popups[1] and build:SaveDB("code")==before)
    assert(controller:open(build))
    render(true)
    c.TotalDPS:Click()
    assert(render()>1)
    local function sorted()
        assert(#db.list==963)
        for i=2,#db.list do assert(db.gain[db.list[i-1].id]>=db.gain[db.list[i].id]) end
    end
    sorted()
    local attack=db.gain[19125]
    assert(attack>0)
    c.TotalEHP:Click()
    render()
    sorted()
    local defence=db.gain[57110]
    assert(defence>0 and build:SaveDB("code")==before)
    local previous=db.cache
    c.close:Click()
    assert(controller:open(build))
    render(true)
    c.TotalEHP:Click()
    render()
    assert(db.cache==previous and db.gain[57110]==defence)
    choose(57110)
    frame()
    assert(build.viewMode=="ITEMS" and tab.slots.Amulet.selItemId==item.id and not tab.displayItem)
    closeEnough(build.calcsTab.mainOutput.TotalEHP,def+defence)
    tab:Undo()
    build.buildFlag=true
    frame()
    closeEnough(build.calcsTab.mainOutput.TotalEHP,def)
    assert(controller:open(build))
    render(true)
    assert(db.cache~=previous)
    choose(19125)
    frame()
    closeEnough(build.calcsTab.mainOutput.TotalDPS,dmg+attack)
    assert(controller:open(build))
    render(true)
    db.controls.search:SetText("19125",true)
    db:SetSortMode("FullDPS")
    render()
    assert(db.gain[19125]==0 and c.remove:IsEnabled())
    c.remove:Click()
    frame()
    closeEnough(build.calcsTab.mainOutput.TotalDPS,dmg)
    assert(#tab.items[item.id].enchantModLines==0 and tab.items[item.id].raw:find("+25 to maximum Mana",1,true))
    assert(controller:open(build))
    render(true)
    choose(11184)
    frame()
    frame()
    assert(build.spec.nodes[11184].isGrantedPassive and build.spec.nodes[11184].isFreeAllocate and tab.sockets[11184]:IsShown())
    tab:Undo()
    build.buildFlag=true
    frame()
    frame()
    assert(not build.spec.nodes[11184].isGrantedPassive)

    -- 0.28.0 includes an anoint on a Normal node. Check the native calculator
    -- grants the same bonus as allocating it, and still only once if both apply.
    local shapeshift=build.spec.nodes[57617]
    local function shape(on)
        build.configTab.input.conditionShapeshifted=on
        build.configTab:BuildModList()
        build.buildFlag=true
        frame()
    end
    local function allocatedDPS()
        local calc=build.calcsTab:GetMiscCalculator()
        return calc({addNodes={[shapeshift]=true}}).TotalDPS
    end
    shape(true)
    local expected=allocatedDPS()
    assert(expected>build.calcsTab.mainOutput.TotalDPS)
    assert(controller:open(build))
    render(true)
    choose(57617)
    frame()
    local env=build.calcsTab.mainEnv
    assert(env.grantedPassives[57617] and env.allocNodes[57617]==shapeshift)
    closeEnough(build.calcsTab.mainOutput.TotalDPS,expected)
    closeEnough(allocatedDPS(),expected)
    shape(nil)
    closeEnough(build.calcsTab.mainOutput.TotalDPS,dmg)
    tab:Undo()
    build.buildFlag=true
    frame()
    assert(not build.calcsTab.mainEnv.grantedPassives[57617] and #tab.items[item.id].enchantModLines==0)

    -- Every result must parse back to the *same* node, including duplicate
    -- names, the two whitespace errors, the unusual socket and apostrophes.
    local draft=new("Item"):Item(item.raw)
    tab:SetDisplayItem(draft)
    assert(not controller:open(build) and tab.displayItem==draft)
    for _,node in ipairs(all) do
        local copy=tab:anointItem(node)
        local mod=copy.enchantModLines[1].modList[1]
        assert(mod.name=="GrantedPassive")
        local resolved=build.spec:ResolveGrantedPassiveNodes(mod.value)
        assert(#resolved==1 and resolved[1].id==node.id,"Anoint resolved to wrong node "..node.id)
    end

    -- Native item editor keeps all other enchantments and pending edits.
    local multi=new("Item"):Item("Rarity: UNIQUE\nSample Charm\nGold Amulet\nImplicits: 2\n{enchant}Allocates Potent Incantation\n{enchant}+10 to Strength\nCan have 2 additional Instilled Modifiers")
    tab:SetDisplayItem(multi)
    tab:AnointDisplayItem(2)
    render(true)
    assert(#db.list==#all-1 and not isValueInArray(db.list,db.db[19125]))
    choose(19183)
    assert(tab.displayItem~=multi and #tab.displayItem.enchantModLines==3 and #multi.enchantModLines==2)
    assert(tab.displayItem.enchantModLines[2].line=="+10 to Strength")
    assert(#tab.items[item.id].enchantModLines==0)
    tab:SetDisplayItem()
    local legacy=new("Item"):Item("Rarity: RARE\nSample Charm\nGold Amulet\nImplicits: 1\n{enchant}Allocates Strike True")
    legacy.id=item.id
    tab:AddItem(legacy,true)
    tab:PopulateSlots()
    tab:AddUndoState()
    build.buildFlag=true
    frame()
    local granted=build.calcsTab.mainEnv.grantedPassives
    assert((not not granted[45177])~=(not not granted[19183]))
    assert(controller:open(build))
    render(true)
    assert(c.status:GetProperty("label"):find("同名"))
    choose(19183)
    frame()
    assert(#tab.items[item.id].enchantModLines==1)
    assert(build.calcsTab.mainEnv.grantedPassives[19183] and not build.calcsTab.mainEnv.grantedPassives[45177])
    local xml=assert(build:SaveDB("code"))
    load(xml)
    frame()
    assert(build.calcsTab.mainEnv.grantedPassives[19183] and not build.calcsTab.mainEnv.grantedPassives[45177])
    if switch then
        switch(false,id)
        frame()
        assert(build.spec.tree.nodes[19125].recipe and not contains(viewTip(19125),"涂油"))
        assert(build.calcsTab.mainEnv.grantedPassives[19183] and not build.calcsTab.mainEnv.grantedPassives[45177])
        load(xml)
        frame()
        assert(build.calcsTab.mainEnv.grantedPassives[19183] and not build.calcsTab.mainEnv.grantedPassives[45177])
        switch(true,id)
        frame()
        assert(contains(viewTip(19125),"涂油") and build.calcsTab.mainEnv.grantedPassives[19183])
    end
    load(fixture)
    ZhCN.active=prev
    output("ANOINT",#all,"verified recipes / 96 native sort modes, Chinese materials, hover, DPS/EHP, undo, XML, multi-instill")
end
