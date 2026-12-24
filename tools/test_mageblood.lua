-- Fully synthetic fixtures. Run against the native 0.28.0 item editor,
-- importer, XML round trip and calculation engine in an isolated profile.
return function(load,output,switch)
    local saved=build:SaveDB("before-mageblood")
    local M=LoadModule("Adapter/CalcFixes/Mageblood")
    local manager=main.pluginManager
    local enabled=manager:enabled("calc-fixes")
    if not enabled then switch(true) end
    assert(manager.byId["calc-fixes"].instance.mageblood)
    assert(manager.byId["calc-fixes"].instance.mageblood==M.install(main,manager))
    assert(M.verified("0.28.0") and not M.verified("0.29.0"))
    local function frame()
        build.buildFlag=true
        runCallback("OnFrame")
        assert(not launch.promptMsg and not manager.byId["calc-fixes"].failed,manager.byId["calc-fixes"].lastError)
    end
    local function db() return build.calcsTab.mainEnv.modDB end
    local function equipped()
        local tab=build.itemsTab
        return assert(tab.items[tab.slots.Belt.selItemId])
    end
    local function sourceStat(name,t,source)
        local n,hits=0,0
        for _,m in ipairs(db().mods[name] or {}) do
            if m.type==t and m.source==(source or "Mageblood") then n,hits=n+m.value,hits+1 end
        end
        return n,hits
    end
    local function stat(name,kind,expected)
        local value,hits=sourceStat(name,kind)
        assert(value==expected and hits==(expected==0 and 0 or 1),name.." "..value.." x"..hits)
    end
    local function ground(expected)
        local value,hits=sourceStat("LifeRegenPercent","BASE","Consecrated Ground")
        assert(value==(expected and 5 or 0) and hits==(expected and 1 or 0),value)
        assert(sourceStat("CurseEffectOnSelf","INC","Consecrated Ground")==(expected and -50 or 0))
    end
    local function config(seconds,moving,manual)
        local ct=build.configTab
        local input=ct.configSets[ct.activeConfigSetId].input
        input.conditionStationary,input.conditionMoving,input.conditionOnConsecratedGround=seconds,moving,manual
        ct:BuildModList()
        frame()
    end
    local function choose(picks)
        local tab=build.itemsTab
        local controls={"displayItemVariant","displayItemAltVariant","displayItemAltVariant2","displayItemAltVariant3"}
        for i,key in ipairs(controls) do
            local c=tab.controls[key]
            assert(c:IsShown() and #c.list==14,key)
            c:SetSel(picks[i])
            assert(c.selIndex==picks[i])
        end
        tab:AddDisplayItem()
        frame()
    end
    build.viewMode="ITEMS"
    build.characterLevel=95
    config(0,false,false)
    local base=assert(main.uniqueDB.list["Mageblood, Utility Belt"])
    local tab=build.itemsTab
    local dbControl=tab.controls.uniqueDB
    dbControl.controls.search.buf="法师之血"
    assert(dbControl:DoesItemMatchFilters(base),"Chinese title search")
    dbControl.controls.search.buf=""
    dbControl:OnSelClick(1,base,true)
    local draft=tab.displayItem
    assert(draft.variant==1 and draft.variantAlt==2 and draft.variantAlt2==3 and draft.variantAlt3==4)
    assert(draft.selectedVersion==2 and draft.allowDuplicateVariants)
    assert(ZhCN.translate("Legacy of Sulphur"):find("硫磺遗产",1,true))
    assert(ZhCN.translate("^xFFFF30Variant: Legacy of Amethyst"):find("第一条遗产：紫晶",1,true))
    choose({13,13,13,13})
    assert(db():Sum("INC",nil,"MagesLegacyEffect")==38)
    assert(db():Sum("BASE",nil,"FlaskInstantRecovery")==20)
    stat("Damage","INC",128)
    ground(false)
    assert(build.calcsTab.mainEnv.conditionsUsed.Stationary and build.calcsTab.mainEnv.conditionsUsed.Moving)
    local xml=build:SaveDB("mage-native")
    load(xml)
    assert(equipped().variant==13 and equipped().variantAlt3==13)
    stat("Damage","INC",128)
    config(1,false,false)
    ground(true)
    config(1,false,true)
    ground(true)
    config(1,true,false)
    ground(false)
    config(1,false,false)
    switch(false)
    frame()
    stat("Damage","INC",128)
    ground(false)
    switch(true)
    frame()
    stat("Damage","INC",128)
    ground(true)
    local beltId=equipped().id
    build.itemsTab.slots.Belt:SetSelItemId(0)
    frame()
    stat("Damage","INC",0)
    ground(false)
    build.itemsTab.slots.Belt:SetSelItemId(beltId)
    frame()
    ground(true)

    local cn={
        id="mage-fixture",inventoryId="Belt",name="法师之血",typeLine="万用腰带",ilvl=84,frameType="3",
        implicitMods={"具有 2 个咒符位","20% 的药剂回复量立即生效"},
        explicitMods={
            {description="你每拥有一个重复的[Legacy|法师遗产]，所有法师遗产效果提高 50%"},
            {description="[LegacyOfRuby|红玉遗产]"},"红玉遗产","蓝玉遗产","硫磺遗产"
        },
    }
    local function import(input)
        build.importTab.controls.charImportItemsClearSkills.state=false
        build.importTab:ImportItemsAndSkills({equipment={input},skills={},level=95})
        build.itemsTab:PopulateSlots()
        frame()
    end
    import(cn)
    assert(cn.name=="法师之血" and cn.explicitMods[2].description=="[LegacyOfRuby|红玉遗产]")
    local function verifyImported()
        local item=equipped()
        assert(item.title=="Mageblood" and item.charmLimit==2 and not item.variantList,item.raw)
        assert(db():Sum("BASE",nil,"LegacyOfRuby")==2)
        assert(db():Sum("BASE",nil,"FlaskInstantRecovery")==20)
        stat("FireResist","BASE",90)
        stat("FireResistMax","BASE",7)
        stat("ColdResist","BASE",90)
        stat("ColdResistMax","BASE",7)
        stat("Damage","INC",90)
        ground(true)
        local summary=table.concat(M.describe(item,build.calcsTab.mainEnv)," ")
        assert(summary:find("+50%",1,true) and summary:find("火抗 +90%",1,true)
            and summary:find("火抗上限 +7%",1,true),summary)
    end
    verifyImported()
    local flat=build:SaveDB("mage-cn")
    load(flat)
    verifyImported()
    local indexed=flat:gsub("Legacy of Ruby","Legacy of 9"):gsub("Legacy of Sulphur","Legacy of 13")
    assert(indexed~=flat)
    load(indexed)
    verifyImported()
    tab=build.itemsTab
    local item=equipped()
    local original=item.raw
    tab:CreateDisplayItemFromRaw(original,false,item.id)
    draft=tab.displayItem
    assert(draft~=item and draft.id==item.id and draft.variant==9 and draft.variantAlt==9
        and draft.variantAlt2==10 and draft.variantAlt3==13,draft.raw)
    assert(equipped().raw==original and not equipped().variantList)
    tab:SetDisplayItem()
    verifyImported()
    tab:CreateDisplayItemFromRaw(original,false,item.id)
    choose({9,9,13,13})
    stat("FireResist","BASE",120)
    stat("FireResistMax","BASE",10)
    stat("Damage","INC",120)
    stat("ColdResist","BASE",0)
    load(build:SaveDB("mage-edited"))
    stat("Damage","INC",120)
    ground(true)
    assert(equipped().uniqueID=="mage-fixture")
    local header="Rarity: UNIQUE\nMageblood\nUtility Belt\nImplicits: 0\n"
    local partial=new("Item"):Item(header.."Legacy of 15\n{disabled}Legacy of 13\nLegacy of 8")
    build.itemsTab:SetDisplayItem(partial)
    assert(not build.itemsTab.displayItem.variantList)
    assert(M.describe(partial)[1]:find("1/4",1,true))
    local missing=new("Item"):Item(header.."Legacy of 13\nLegacy of 13")
    assert(M.describe(missing)[1]:find("未识别重复增效词缀",1,true))
    build.itemsTab:SetDisplayItem()
    local clipboard=new("Item"):Item("稀有度：传奇\n法师之血\n万用腰带\nImplicits: 0\n硫磺遗产\n红玉遗产")
    assert(clipboard.title=="Mageblood" and M.describe(clipboard)[1]:find("2/4",1,true))
    local other=header:gsub("Mageblood","Other").."Legacy of 13"
    assert(M.raw(other)==other)
    local tw=M.raw("魔血\n實用腰帶\n堅岩之遺\n石化之遺\n")
    assert(tw:find("Legacy of Basalt",1,true) and tw:find("Legacy of Granite",1,true))

    -- Unrecognized numeric affix IDs force the native fallback even for
    -- fully describable stats. No description array is present here.
    local idOnly={
        id="mage-stats",inventoryId="Belt",name="Mageblood",typeLine="Utility Belt",ilvl=84,frameType=3,
        mods={
            implicit={
                {id="TestCharm",stats={local_charm_slots=2}},
                {id="TestFlask",stats={["flask_recovery_amount_%_to_recover_instantly"]=20}},
            },
            explicit={
                {id="TestLegacy1",stats={local_unique_mages_legacy_1=9}},
                {id="TestLegacy2",stats={local_unique_mages_legacy_2=9}},
                {id="TestLegacy3",stats={local_unique_mages_legacy_3=10}},
                {id="TestLegacy4",stats={local_unique_mages_legacy_4=13}},
                {id="TestBonus",stats={["local_unique_mages_legacy_effect_+%_per_duplicate_mages_legacy"]=50}},
            },
        },
    }
    import(idOnly)
    verifyImported()
    assert(not idOnly.explicitMods and not idOnly.implicitMods)
    idOnly.explicitMods=cn.explicitMods
    idOnly.implicitMods=cn.implicitMods
    import(idOnly)
    verifyImported()

    -- Mixed-language item text in an otherwise English build. No account,
    -- item identifier, character equipment or build export is needed.
    local mixed=header.."All Mage's Legacies have 39% increased effect per duplicate Mage's Legacy you have\n"
        .."水银 继承\n灰岩 继承\n黄金 继承\n水银 继承"
    local function rarity(out,value,magic)
        assert(math.abs(out.EffectiveLootRarityMod-value)<1e-6,"Rarity factor "..out.EffectiveLootRarityMod)
        assert(out.LootRarityMagicEnemies==magic,"Magic rarity "..out.LootRarityMagicEnemies)
        assert(math.abs(data.powerStatList.GetFromOutput(out,{stat="EffectiveLootRarityMod"})-value)<1e-6)
    end
    local function mixedCheck()
        local item=equipped()
        assert(db():Sum("BASE",nil,"LegacyOfQuicksilver")==2)
        assert(db():Sum("INC",nil,"MagesLegacyEffect")==39)
        stat("MovementSpeed","INC",41)
        stat("ElementalResist","BASE",62)
        stat("LootRarity","INC",62)
        ground(false)
        local ct=build.calcsTab
        rarity(ct.mainOutput,1.62,0)
        rarity(ct.calcsOutput,1.62,0)
        local calc,baseOutput=ct:GetMiscCalculator()
        rarity(baseOutput,1.62,0)
        local bare=calc({repSlotName="Belt"},false)
        rarity(bare,1,0)
        assert(math.abs(baseOutput.EffectiveMovementSpeedMod-bare.EffectiveMovementSpeedMod-0.41)<1e-6)
        for _,elem in ipairs({"Fire","Cold","Lightning"}) do
            local field=elem.."ResistTotal"
            assert(baseOutput[field]-bare[field]==62,field)
        end
        rarity(calc({repSlotName="Belt",repItem=item},false),1.62,0)
        local line=M.describe(item)[1]
        assert(line:find("4/4",1,true) and line:find("+39%",1,true),line)
    end
    local function mixedLoad(raw)
        load('<PathOfBuilding2><Build targetVersion="0_1" className="Sorceress" level="95" viewMode="ITEMS"/>'
            ..'<Items activeItemSet="1"><Item id="1">\n'..raw..'\n</Item><ItemSet id="1">'
            ..'<Slot name="Belt" itemId="1"/></ItemSet></Items></PathOfBuilding2>')
        mixedCheck()
    end
    mixedLoad(mixed)
    switch(false)
    frame()
    stat("LootRarity","INC",62)
    rarity(build.calcsTab.mainOutput,1,0) -- native 0.28.0 reads before the legacy
    switch(true)
    frame()
    mixedCheck()
    load(build:SaveDB("mage-mixed"))
    mixedCheck()
    local mixedDraft=new("Item"):Item(mixed)
    build.itemsTab:SetDisplayItem(mixedDraft)
    draft=build.itemsTab.displayItem
    assert(draft.variant==8 and draft.variantAlt==3 and draft.variantAlt2==5 and draft.variantAlt3==8)
    build.itemsTab:SetDisplayItem()
    mixedLoad(mixed:gsub("水银 继承","水银继承",1):gsub("灰岩 继承","灰岩    \t继承")
        :gsub("黄金 继承","黄金　继承"):gsub("水银 继承","水银\194\160继承"))
    local withRarity=new("Item"):Item(mixed.."\n10% increased Rarity of Items found"
        .."\n10% more Rarity of Items found\n17% increased Rarity of Items dropped by slain Magic Enemies")
    local compare=build.calcsTab:GetMiscCalculator()
    rarity(compare({repSlotName="Belt",repItem=withRarity},false),1.892,89)
    rarity(compare({repSlotName="Belt"},false),1,0)

    -- Pin each stat to the engine's unscaled output, including numeric
    -- aliases. One instance only, even through repeated hot toggles.
    local expected={
        {"ChaosResist","BASE",45},{"Armour","INC",150},{"ElementalResist","BASE",45},{"CritChance","INC",75},
        {"LootRarity","INC",45},{"Armour","BASE",2000},{"Evasion","BASE",2000},{"MovementSpeed","INC",30},
        {"FireResist","BASE",60},{"ColdResist","BASE",60},{"Speed","INC",30},{"Evasion","INC",150},
        {"Damage","INC",60},{"LightningResist","BASE",60},
    }
    config(1,false,false)
    local en={id="mage-en",inventoryId="Belt",name="Mageblood",typeLine="Utility Belt",frameType=3,ilvl=84}
    for i,row in ipairs(expected) do
        en.explicitMods={"Legacy of "..i}
        import(en)
        stat(unpack(row))
        ground(i==13)
        if i==14 then stat("LightningResistMax","BASE",5) end
    end

    -- A direct modifier enters the engine earlier than the matching legacy.
    -- Compare FINAL results for every type to catch output timing errors.
    load([=[<PathOfBuilding2>
    <Build targetVersion="0_1" className="Sorceress" level="95" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="ITEMS"/>
    <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
        <Gem nameSpec="Fireball" skillId="FireballPlayer" enabled="true" level="12" quality="10"/>
    </Skill></SkillSet></Skills>
    </PathOfBuilding2>]=])
    local calc=build.calcsTab:GetMiscCalculator()
    local direct={
      {"ChaosResistTotal","+45% to Chaos Resistance"},{"Armour","150% increased Armour"},
      {"ColdResistTotal","+45% to all Elemental Resistances"},{"CritChance","75% increased Critical Hit Chance"},
      {"EffectiveLootRarityMod","45% increased Rarity of Items found"},{"Armour","+2000 to Armour"},
      {"Evasion","+2000 to Evasion Rating"},{"EffectiveMovementSpeedMod","30% increased Movement Speed"},
      {"FireResistTotal","+60% to Fire Resistance\n+5% to maximum Fire Resistance","MissingFireResist"},
      {"ColdResistTotal","+60% to Cold Resistance\n+5% to maximum Cold Resistance","MissingColdResist"},
      {"Speed","30% increased Skill Speed"},{"Evasion","150% increased Evasion Rating"},
      {"TotalDPS","60% increased Damage"},
      {"LightningResistTotal","+60% to Lightning Resistance\n+5% to maximum Lightning Resistance","MissingLightningResist"},
    }
    local function get(line)
        local item=new("Item"):Item(header.."+100 to Armour\n+100 to Evasion Rating\n"..line)
        return calc({repSlotName="Belt",repItem=item},false)
    end
    local bare=get("")
    for i,r in ipairs(direct) do
        local a=get("Legacy of "..i)
        local b=get(r[2])
        local field=r[1]
        assert(a[field]~=bare[field] and a[field]==b[field],field.." final output")
        if r[3] then assert(a[r[3]]==b[r[3]],r[3].." maximum resistance") end
    end
    if not enabled then switch(false) end
    load(saved)
    output("MAGEBLOOD","14 final outputs, duplicate scaling, ground, mixed imports, XML, editor and Gold sorting OK")
end
