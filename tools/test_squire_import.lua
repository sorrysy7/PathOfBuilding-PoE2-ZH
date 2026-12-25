-- Fully synthetic inputs only. Run the real Import/Export controls, native
-- item decoder and skill group selection in a disposable headless profile.
return function(load,output,switch)
    local P=LoadModule("Adapter/CalcFixes/SquirePlan")
    local initial=build:SaveDB("code")
    local inflate,confirm,fetch=Inflate,main.OpenConfirmPopup,buildSites.DownloadBuild
    local pending
    main.OpenConfirmPopup=function(_,_,_,_,cb) pending=cb end
    buildSites.DownloadBuild=function() error("Local import tried to download a build") end
    Inflate=function(s) return s end
    local function frame()
        runCallback("OnFrame")
        assert(not launch.promptMsg,launch.promptMsg)
        return build.calcsTab.mainOutput
    end
    local function code(xml)
        return (common.base64.encode(xml):gsub("%+","-"):gsub("/","_"))
    end
    local function enter(input)
        local tab=build.importTab
        local c=tab.controls
        c.importCodeIn:SetText(input,true)
        assert(tab.importCodeValid and c.importCodeGo:IsEnabled(),tab.importCodeDetail)
        return c
    end
    local function go(c)
        pending=nil
        c.importCodeGo.onClick()
        if pending then pending() end
        return frame()
    end
    local function open(xml)
        build:Shutdown()
        build:Init(main.buildPath.."Fixture.xml","Fixture",xml)
        build.viewMode="IMPORT"
        frame()
        return build.importTab.controls
    end
    local function click(ctl)
        local mouse=GetCursorPos
        local x,y=ctl:GetPos()
        GetCursorPos=function() return x+4,y+4 end
        assert(ctl:IsEnabled() and ctl:IsShown() and ctl:IsMouseOver())
        ctl:OnKeyDown("LEFTBUTTON")
        ctl:OnKeyUp("LEFTBUTTON")
        GetCursorPos=mouse
    end
    local prefix=[=[{"character":{"name":"PrivateFixtureName","class":"Knight","level":92,
        "passives":{"hashes":[52006]},
        "equipment":[{"id":"same","inventoryId":"Helm","name":"Knight Helmet","typeLine":"Vermeil Circlet","ilvl":70,"frameType":2}],
        "skills":[{"typeLine":"Fireball"},{"typeLine":"Summon Squire","socketedItems":[{"typeLine":"Whirling Assault"},{"typeLine":"Tempest Bell"}]}]]=]
    local gear=[[,"squire":[
        {"inventoryId":"MercenaryCompanionWeapon","typeLine":"Aeonic Quarterstaff","name":"My Staff","ilvl":81,
         "frameType":2,"id":"same","explicitMods":["12% increased Attack Speed"]},
        {"inventoryId":"MercenaryCompanionHelm","name":"My Helmet","typeLine":"Vermeil Circlet","ilvl":78,"frameType":2,"id":"same"},
        {"inventoryId":"MercenaryCompanionBodyArmour","name":"My Armour","typeLine":"Vagabond Armour","ilvl":78,"frameType":2},
        {"inventoryId":"MercenaryCompanionGloves","name":"My Gloves","typeLine":"Fine Bracers","ilvl":78,"frameType":2},
        {"inventoryId":"MercenaryCompanionBoots","name":"My Boots","typeLine":"Trimmed Greaves","ilvl":78,"frameType":2}]]
    local full,missing=prefix..gear.."]}}",prefix.."}}"
    local function assertReal(source)
        local plan=assert(P.load(build))
        assert(plan.gearSource==source and plan.source=="owner")
        local items,stale=P.items(plan,build.itemsTab)
        assert(not stale and items["Weapon 1"].title=="My Staff")
        assert(plan.refs["Weapon 2"]==0 and not items["Weapon 2"])
        assert(items.Helmet.title=="My Helmet" and items.Gloves and items.Boots and items["Body Armour"])
        local tab=build.itemsTab
        local hero=tab.slots.Helmet.selItemId
        assert(hero~=plan.refs.Helmet and tab.items[hero].title=="Knight Helmet")
        assert(tab.slots["Weapon 1"].selItemId==0)
        local out=build.calcsTab.mainOutput
        assert(build.mainSocketGroup==2 and out.SquireDPS and out.SquireDPS>0 and not out.SquireExample)
        return plan,out.SquireDPS
    end
    for _,bad in ipairs({full.."garbage",prefix..",}}",prefix..' "squire":[]}}',
        prefix..',"squire":{}}}',prefix..',"access_token":"unused"}}',prefix..',"note":{"Cookie":"unused"}}',
        '{"character":{"class":"Knight"}}','{"character":null}'}) do
        build.importTab.controls.importCodeIn:SetText(bad,true)
        assert(not build.importTab.importCodeValid and not build.importTab.zhCharacter)
    end
    local c=build.importTab.controls
    local paste,down=Paste,IsKeyDown
    Paste=function() return full end
    IsKeyDown=function(key) return key=="CTRL" end
    c.importCodeIn:SelectAll()
    c.importCodeIn:OnKeyDown("v")
    Paste,IsKeyDown=paste,down
    local ch=assert(build.importTab.zhCharacter)
    assert(ch.squire[1].typeLine=="Aeonic Quarterstaff" and not c.keepSquire.state)
    go(c)
    local plan,dps=assertReal("import")
    assert(#build.itemsTab.itemOrderList==6)
    assert(P.items(plan,build.itemsTab)["Weapon 1"].weaponData[1].AttackSpeedInc==12)
    local xml=assert(build:SaveDB("code"))
    assert(not xml:find("PrivateFixtureName") and not xml:find('id%d="%-1"'))
    load((xml:gsub('gearSource="import"','')))
    local _,again=assertReal("import")
    assert(math.abs(again-dps)<0.001)
    -- An exported, inactive Squire ItemSet does not become the Knight's gear.
    local items={'<ItemSet id="2" title="Squire">'}
    for _,slot in ipairs(P.slots) do
        items[#items+1]=('<Slot name="%s" itemId="%d"/>'):format(slot,plan.refs[slot])
    end
    items[#items+1]="</ItemSet>"
    local bare=xml:gsub("<SquirePlan .-/>",""):gsub('mainSocketGroup="2"','mainSocketGroup="1"')
    assert(not bare:find("<SquirePlan"))
    local setXML=bare:gsub("</Items>",table.concat(items).."</Items>")
    load(setXML)
    assertReal("import")
    assert(build.itemsTab.activeItemSetId==1)
    load(bare)
    assert(not P.load(build))
    -- Every old item ID is already occupied. Carrying to the same character
    -- must allocate fresh IDs instead of reusing one of these unrelated items.
    local incoming=bare:gsub("My Staff","Other Staff"):gsub("My Helmet","Other Helmet")
    for _,partial in ipairs({true,false}) do
        open(xml)
        c=enter(code(incoming))
        if partial then click(c.syncOnly) end
        click(c.keepSquire)
        go(c)
        local kept=assertReal("kept")
        assert(kept.refs.Helmet~=plan.refs.Helmet and build.itemsTab.items[plan.refs.Helmet].title=="Other Helmet")
        assert(not build.importTab.controls.keepSquire.state)
        open(xml)
        c=enter(code(incoming))
        if partial then click(c.syncOnly) end
        go(c)
        assert(not P.load(build),"stale plan leaked across imports")
        open(xml)
        c=enter(code(xml))
        if partial then click(c.syncOnly) end
        click(c.keepSquire)
        go(c)
        assertReal("import")
        assert(#build.itemsTab.itemOrderList==6)
    end
    open(xml)
    build.notesTab.controls.edit:SetText("local only",true)
    c=enter(missing)
    click(c.syncOnly)
    click(c.keepSquire)
    go(c)
    assertReal("kept")
    assert(build.notesTab.controls.edit.buf=="local only")
    c=enter(missing)
    click(c.keepSquire)
    c.importCodeMode:SetSel(3)
    assert(not c.keepSquire.state and not c.keepSquire:IsEnabled())
    c.importCodeMode:SetSel(2)
    go(c)
    assert(not P.load(build))
    open(xml)
    c=enter(prefix..',"squire":[]}}')
    click(c.keepSquire)
    go(c)
    assertReal("kept")
    c=enter(prefix..',"squire":[{"inventoryId":"MercenaryCompanionBoots","name":"Other","typeLine":"Trimmed Greaves","ilvl":72,"frameType":2}]}}')
    click(c.keepSquire)
    go(c)
    local part=assert(P.load(build))
    assert(part.refs.Boots>0 and part.gearSource=="import")
    for i=1,5 do assert(part.refs[P.slots[i]]==0) end
    assert(not build.calcsTab.mainOutput.SquireDPS)
    -- A malformed item fails after staging and restores unsaved local work.
    open(xml)
    build.notesTab.controls.edit:SetText("recover",true)
    local invalid=full:gsub("Aeonic Quarterstaff","Unknown Fixture Base")
    go(enter(invalid))
    assert(main.popups[1] and build.notesTab.controls.edit.buf=="recover")
    main:ClosePopup()
    assertReal("import")
    Inflate,main.OpenConfirmPopup,buildSites.DownloadBuild=inflate,confirm,fetch
    load(initial)
    output("SQUIRE_IMPORT","Local JSON, independent slots, native and plugin XML, remap, opt-in, rollback")
end
