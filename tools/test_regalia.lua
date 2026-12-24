-- Local fixtures exercise the real character importer, item parser, editor
-- and XML loader. No account credentials, IDs or build exports are required.
return function(load,output,switch)
    local saved=build:SaveDB("before-regalia")
    local R=LoadModule("Adapter/CalcFixes/CraftRegalia")
    local A=LoadModule("Adapter/CalcFixes/CraftAugments")
    local id,slot="equipment-craft","Body Armour"
    local function frame()
        build.buildFlag=true
        runCallback("OnFrame")
        assert(not launch.promptMsg and main.pluginManager:enabled(id),main.pluginManager.byId[id].lastError)
    end
    local function db() return build.calcsTab.mainEnv.modDB end
    local function stat(key,t) return db():Sum(t or "BASE",nil,key) end
    local function equipped()
        local tab=build.itemsTab
        return assert(tab.items[tab.slots[slot].selItemId])
    end
    local function import(input)
        build.importTab.controls.charImportItemsClearSkills.state=false
        build.importTab:ImportItemsAndSkills({equipment={input},skills={},level=95})
        build.itemsTab:PopulateSlots()
        frame()
        return equipped()
    end
    local function count(n)
        assert(db():GetMultiplier("RunesSocketedInBody Armour")==n)
        assert(R.count(equipped())==n)
    end
    build.characterLevel=95
    build.viewMode="ITEMS"
    frame()
    local life,str,chaos,pct,regen=stat("Life"),stat("Str"),stat("ChaosResist"),stat("Life","INC"),stat("LifeRegenPercent")
    local cn={
        id="fixture",inventoryId="BodyArmour",name="无生之辱",typeLine="恢弘盛装",
        ilvl=84,frameType="3",corrupted=true,properties={{name="[Quality|品质]",values={{"+20%",1}}}},
        explicitMods={
            {description="[Armour|护甲]、[Evasion|闪避]和[EnergyShield|能量护盾]提高 350%"},
            {description="每个镶嵌的插槽使所有[Attributes|属性] +7"},
            {description="每个镶嵌的插槽使[Resistances|混沌抗性] +12%"},
            {description="每个镶嵌的插槽使生命上限 +54"},
        },
        runeMods={"+270 生命上限","生命上限提高 5%","生命每秒再生 1.5%","[ShamanOnlyMods|羁绊]： +60 生命上限"},
        sockets={},socketedItems={{socket=0,baseType="佳华尼的灵核"},{socket=1,typeLine="特克罗的凝视"}},
    }
    for i=1,5 do
        cn.sockets[i]={type="rune",group=i-1}
        if i>=3 then cn.socketedItems[i]={baseType="完美身躯符文",socket=i-1} end
    end
    local function check()
        local item=equipped()
        count(5)
        assert(R.is(item) and item.corrupted and item.quality==20 and not A.canCorrupt(item))
        assert(item.armourData.Armour==983 and item.armourData.Evasion==891 and item.armourData.EnergyShield==270)
        assert(item.runes[1]=="Soul Core of Jiquani" and item.runes[2]=="Tecrod's Gaze")
        assert(stat("Life")==life+5*54+3*90+35*2)
        assert(stat("Str")==str+35 and stat("ChaosResist")==chaos+60)
        assert(stat("Life","INC")==pct+5 and stat("LifeRegenPercent")==regen+1.5)
        local text=R.describe(item)
        assert(text:find("+270",1,true) and text:find("+60%",1,true) and text:find("+35",1,true),text)
    end
    import(cn)
    check()
    assert(cn.name=="无生之辱" and cn.properties[1].name=="[Quality|品质]" and cn.socketedItems[1].baseType=="佳华尼的灵核")
    local xml=build:SaveDB("cn-regalia")
    load(xml)
    check()
    import(cn)
    check()

    local aggregate=copyTable(cn)
    aggregate.socketedItems=nil
    import(aggregate)
    count(5)
    assert(stat("Life")==life+610 and stat("Life","INC")==pct+5 and stat("LifeRegenPercent")==regen+1.5)
    load(build:SaveDB("aggregate-runes"))
    count(5)
    assert(stat("Life")==life+610)
    local raw="Rarity: UNIQUE\nMorior Invictus\nGrand Regalia\n"
    local endMods="+60 to maximum Life per Socket filled\n+10% to all Elemental Resistances per Socket filled"
    local function legacy(lines,n)
        local item=new("Item"):Item(raw..lines..endMods)
        assert(item.itemSocketCount==4 and R.count(item)==n,lines)
        assert(R.raw(R.raw(item.raw))==R.raw(item.raw))
        return item
    end
    local none=("Rune: None\n"):rep(4)
    local blank="Sockets: S S S S\n"..none
    local iron="16% increased Armour, Evasion and Energy Shield\n"
    legacy(blank.."Implicits: 0\n",0)
    legacy("Rune: Iron Rune\nRune: None\nRune: Iron Rune\nImplicits: 0\n",2)
    legacy(blank.."Implicits: 3\n"..("{rune}"..iron):rep(3),3)
    legacy(blank.."Implicits: 1\n{enchant}{rune}48% increased Armour, Evasion and Energy Shield\n",3)
    local other="Rarity: NORMAL\nRusted Cuirass\nSockets: S S\nImplicits: 0"
    assert(R.raw(other)==other)
    local item=import({id="fixture",inventoryId="BodyArmour",name="不败亡者",typeLine="宏伟华服",frameType=3,
        socketedItems={{socket=3,baseType="Iron Rune"},{socket=0,baseType="Iron Rune"}},
        explicitMods={"每个镶嵌的插槽使生命上限 +60","每个镶嵌的插槽使所有元素抗性 +10%","+14 to Spirit per Socket filled"}})
    count(2)
    assert(item.runes[4]=="Iron Rune" and item.runes[2]=="None" and stat("Life")==life+120)
    local function panel()
        build.itemsTab.controls.zhCraft:Click()
        main.popups[1].controls.slotEdit5:Click()
        frame()
        local s=assert(main.pluginManager.byId[id].instance.bench)
        return s,s.controls
    end
    local s,c=panel()
    assert(c.corrupt:IsEnabled() and c.regalia and c.fill)
    c.corrupt:Click()
    assert(s.item.corrupted and s.index==5 and R.count(s.item)==2 and c.fill:IsEnabled())
    assert(not c.corrupt:IsEnabled() and s.current.Life==s.initial.Life)
    c.fill:Click()
    assert(s.item.runes[5]==R.marker and R.count(s.item)==3,s.error)
    assert(s.current.FireResistTotal==s.initial.FireResistTotal+10 and s.current.Spirit==s.initial.Spirit+14)
    assert(equipped()==item and item.itemSocketCount==4)
    c.socket2:Click()
    s:change("Body Rune")
    assert(s.item.runes[2]=="Body Rune" and s.item.runes[5]==R.marker,s.error)
    c.save:Click()
    frame()
    count(4)
    local combined=stat("Life")
    assert(combined>life+240 and stat("ElementalResist")==40)
    load(build:SaveDB("filled-only"))
    count(4)
    assert(equipped().runes[5]==R.marker and stat("Life")==combined)
    local tip=new("Tooltip"):Tooltip()
    build.itemsTab:AddItemTooltip(tip,equipped(),build.itemsTab.slots[slot],nil,450)
    s,c=panel()
    c.socket5:Click()
    c.clear:Click()
    assert(R.count(s.item)==3 and s.current.FireResistTotal==s.initial.FireResistTotal-10)
    c.save:Click()
    frame()
    count(3)
    assert(stat("Life")==combined-60 and stat("ElementalResist")==30)
    switch(false,id)
    switch(true,id)
    frame()
    count(3)
    assert(stat("Life")==combined-60)
    load(saved)
    output("REGALIA","character import, Chinese equipment, legacy sockets, chest-only bonus, preview and XML")
end
