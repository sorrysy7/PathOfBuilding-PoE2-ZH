-- Run in the disposable headless profile. All save/load operations stay in
-- memory, including the optional equipped-build checks before the fixture.
return function(load, output)
    local A = LoadModule("Adapter/CalcFixes/CraftAugments")
    local function frame()
        runCallback("OnFrame")
        assert(not launch.promptMsg, launch.promptMsg)
    end
    local function itemIn(name)
        local tab = build.itemsTab
        return tab.items[tab.slots[name].selItemId]
    end
    local function near(x,y)
        return math.abs(x - y) < 0.0001 * math.max(1, math.abs(x))
    end
    local function compare(left, right)
        for _, stat in ipairs({"CombinedDPS", "Life", "Armour", "TotalEHP", "FireResistTotal"}) do
            assert(near(left[stat], right[stat]), "Augment preview disagrees with equipped " .. stat)
        end
    end
    local function find(rows, name)
        for n,r in ipairs(rows) do
            if r.name == name then return n,r end
        end
    end
    assert(A.install(build))
    local original = assert(build:SaveDB("augments"))
    local function restore(xml)
        A.uninstall(build)
        load(xml)
        assert(A.install(build))
    end

    -- When the caller supplied an equipped fixture, compare installed and
    -- removed augments on the actual weapon set. Never emit the source XML.
    local checked = 0
    local suffix = ({ "", " Swap", " Set 3" })[build.calcsTab.mainEnv.weaponSet or 1]
    for _, slot in ipairs({"Weapon 1"..suffix, "Weapon 2"..suffix, "Helmet", "Body Armour", "Gloves", "Boots"}) do
        local current = itemIn(slot)
        local name = current and current.runes[1]
        if name and name ~= "None" then
            local removed = A.change(build,current,1,"None",slot)
            if removed then
                local back = A.change(build,removed,1,name,slot)
                if back then
                    assert(back.id == current.id and back ~= current)
                    local before,after = A.compare(build,current,back,slot)
                    if before then
                        compare(before,after)
                        local tab = build.itemsTab
                        local replacement = A.change(build,current,1,
                            name == "Greater Iron Rune" and "Body Rune" or "Greater Iron Rune",slot)
                        for _, change in ipairs({removed,replacement}) do
                            local _,expected = A.compare(build,current,change,slot)
                            tab:AddItem(change,true)
                            tab:PopulateSlots()
                            build.buildFlag = true
                            frame()
                            compare(expected,build.calcsTab.mainOutput)
                        end
                        tab:AddItem(current,true)
                        tab:PopulateSlots()
                        build.buildFlag = true
                        frame()
                        compare(before,build.calcsTab.mainOutput)
                        checked = checked + 1
                    end
                end
            end
        end
    end

    local skill = data.skills.EvisceratePlayer
    local gem = data.gems[data.gemForSkill[skill]]
    restore(([=[<PathOfBuilding2>
  <Build targetVersion="0_1" className="Warrior" level="90" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="ITEMS"/>
  <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
      <Gem nameSpec="%s" skillId="EvisceratePlayer" gemId="%s" variantId="%s" enabled="true" level="18" quality="0"/>
  </Skill></SkillSet></Skills>
  <Items activeItemSet="1"><Item id="1">
Rarity: NORMAL
Greatsword
Item Level: 80
Implicits: 0
</Item><Item id="2">
Rarity: NORMAL
Rusted Cuirass
Item Level: 80
Implicits: 0
</Item><Item id="3">
Rarity: NORMAL
Rusted Greathelm
Item Level: 80
Implicits: 0
</Item><ItemSet id="1"><Slot name="Weapon 1" itemId="1"/><Slot name="Body Armour" itemId="2"/><Slot name="Helmet" itemId="3"/></ItemSet></Items>
</PathOfBuilding2>]=]):format(skill.name,gem.gameId,gem.variantId))
    local tab = build.itemsTab
    local weapon, body, helm = itemIn("Weapon 1"), itemIn("Body Armour"), itemIn("Helmet")
    local baseline = build.calcsTab.mainOutput
    assert(baseline.CombinedDPS > 0)
    assert(A.capacity(weapon)==2 and A.capacity(body)==2 and A.capacity(helm)==1)
    assert(A.ceiling(helm)==3 and not A.resize(build,helm,2))
    assert(A.resize(build,helm,2,true).itemSocketCount==2)
    assert(not A.resize(build,body,7,true))
    local raw = body.raw
    local empty = assert(A.resize(build,body,2))
    assert(body.raw==raw and body.itemSocketCount==0 and #body.runeModLines==0)
    assert(not A.change(build,empty,0,"Body Rune"))
    assert(not A.change(build,empty,3,"Body Rune"))
    assert(not A.change(build,empty,1,"The Greatwolf's Rune of Claws"))
    local low = {itemsTab=tab,calcsTab=build.calcsTab,characterLevel=15}
    assert(not A.change(low,empty,1,"Greater Iron Rune"))
    assert(not find(A.list(low,empty,1),"Greater Iron Rune"))
    assert(find(A.list(low,empty,1),"Iron Rune"))

    local ancient = assert(A.change(build,empty,1,"Guatelitzi's Thesis"))
    assert(not A.change(build,ancient,2,"Quipolatl's Thesis"), "Shared AncientAugment limit")
    local hat = assert(A.resize(build,helm,1))
    tab.items[helm.id] = assert(A.change(build,hat,1,"Quipolatl's Thesis"))
    assert(not A.change(build,empty,1,"Guatelitzi's Thesis"), "Equipped slot limit")
    assert(A.change(build,tab.items[helm.id],1,"Guatelitzi's Thesis"), "Replacing same slot counts twice")
    tab.items[helm.id] = helm
    -- A disabled chest stays selected in the editor but contributes no limits.
    local rain = new("Item"):Item("Rarity: UNIQUE\nThe Bringer of Rain\nDecorated Helm\nSockets: S\nImplicits: 0\nCan't use Body Armour")
    rain.id = helm.id
    tab.items[helm.id], tab.items[body.id] = rain, ancient
    build.buildFlag = true
    frame()
    local activeGear = build.calcsTab.mainEnv.player.itemList
    assert(activeGear.Helmet and not activeGear["Body Armour"], "Disabled chest fixture")
    local free = A.change(build,rain,1,"Quipolatl's Thesis","Helmet")
    assert(free, "Disabled chest still occupies augment limit")
    tab.items[helm.id], tab.items[body.id] = helm, body
    build.buildFlag = true
    frame()

    -- A soul core and a rune can grant separate accuracy rolls.
    local aim = assert(A.change(build,assert(A.resize(build,weapon,2)),1,"Soul Core of Vizoma"))
    aim.runeModLines[1].disabled = true
    local mixed = assert(A.change(build,aim,2,"Vision Rune"))
    local disabled, active = 0, 0
    for _, line in ipairs(mixed.runeModLines) do
        if line.line:find("to Accuracy Rating",1,true) then
            if line.disabled then disabled = disabled + 1 else active = active + 1 end
        end
    end
    assert(disabled == 1 and active == 1, "Mixed accuracy augments lost their individual toggles")

    local bound = assert(A.change(build,empty,1,"Atziri's Soul Core of Vitality"))
    assert(not A.change(build,bound,1,"None") and A.list(build,bound,1)[1].locked)
    local foreign = assert(A.clone(empty))
    foreign.runes[1] = "Future Augment"
    tab:SetDisplayItem(foreign)
    assert(foreign.runes[1]=="Future Augment" and not A.change(build,foreign,2,"Body Rune"))
    assert(tab.controls.displayItemRune1:GetSelValue().locked)
    local corrupt = assert(A.clone(empty))
    corrupt.corrupted=true
    assert(not A.resize(build,corrupt,1))
    assert(not A.change(build,corrupt,1,"Serle's Triumph") and A.change(build,corrupt,1,"Greater Iron Rune"))
    corrupt.corrupted,corrupt.sanctified=false,true
    assert(not A.change(build,corrupt,1,"Serle's Triumph") and A.change(build,corrupt,1,"Greater Iron Rune"))
    corrupt.sanctified,corrupt.mirrored=false,true
    assert(not A.change(build,corrupt,1,"Greater Iron Rune"))
    local locked = new("Item"):Item("Rarity: NORMAL\nRusted Greathelm\nImplicits: 1\nHas no Sockets")
    assert(A.capacity(locked)==0)
    local soul = new("Item"):Item("Rarity: NORMAL\nRusted Cuirass\nSockets: S\nImplicits: 1\nOnly Soul Cores can be Socketed in this item")
    assert(not A.change(build,soul,1,"Greater Iron Rune"))
    assert(A.change(build,soul,1,"Guatelitzi's Thesis"))

    local iron = "Greater Iron Rune"
    local function socketed(base)
        return new("Item"):Item("Rarity: NORMAL\n"..base.."\nSockets: S\nImplicits: 0")
    end
    local trap = new("Item"):Item("Rarity: NORMAL\nBasket Trap\nImplicits: 0")
    tab:SetDisplayItem(trap)
    assert(A.capacity(trap)==2 and tab.controls.displayItemSocketRune:IsShown())
    assert(tab.controls.displayItemSectionSockets:GetProperty("height")==28)
    assert(A.change(build,assert(A.resize(build,trap,2)),1,"Ancient Rune of Mechanism"))
    local shield = socketed("Splintered Tower Shield")
    assert(A.capacity(shield)==1 and A.change(build,shield,1,iron).armourData.Armour==21)
    assert(not A.change(build,shield,1,"Legacy of Dunkelhalt")) -- bucklers only
    assert(A.change(build,shield,1,"Legacy of Oaksworn"))
    local sword, blades = socketed("Shortsword"),"Ancient Rune of Blades"
    assert(not A.change(build,sword,1,"Ancient Rune of Mechanism"))
    assert(not A.change(build,shield,1,blades))
    for _, base in ipairs({sword,socketed("Greatsword")}) do
        local edited = assert(A.change(build,base,1,blades))
        assert(edited.runeModLines[1].line=="20% reduced Movement Speed Penalty while Readied")
        assert(#edited.runeModLines==2 and #A.clone(edited).runeModLines==2)
    end
    local unique = new("Item"):Item("Rarity: UNIQUE\nGreentusk\nSanctuary Sword\nSockets: S\nImplicits: 0")
    assert(A.change(build,sword,1,"Legacy of Greentusk"))
    assert(not A.change(build,unique,1,"Legacy of Greentusk"))
    assert(not A.change(build,unique,1,"Serle's Triumph"))
    assert(not A.change(build,unique,1,"Aldur's Legacy"))
    assert(not A.change(build,sword,1,"Masterwork Rune"))
    assert(not A.change(build,sword,1,"Breath of Aldur"))
    assert(not A.change(build,socketed("Stocky Mitts"),1,"Cadigan's Epiphany"))
    -- Bonded is a conditional second line, not another unconditional roll.
    local leech = assert(A.change(build,sword,1,"Body Rune"))
    local function bonus(bonded)
        local total = 0
        for _, m in ipairs(leech:GetActiveModListForSlotNum(1,bonded)) do
            if m.name == "Life" and m.type == "INC" then total = total + m.value end
        end
        return total
    end
    assert(bonus(false)==0 and bonus(true)==5 and bonus(false)==0)
    local wand = new("Item"):Item("Rarity: UNIQUE\nRuneseeker's Call\nRunic Fork\nSockets: S S S S S\nImplicits: 0\nOnly Runes can be Socketed in this item\n100% increased effect of Socketed Runes")
    assert(A.capacity(wand)==5 and not A.change(build,wand,1,"Soul Core of Quipolatl"))
    for i=1,5 do
        wand = assert(A.change(build,wand,i,"Body Rune"))
        assert(wand.baseModList:Sum("BASE",nil,"EnergyShield")==i*90)
    end
    assert(A.clone(wand).baseModList:Sum("BASE",nil,"EnergyShield")==450)
    assert(A.change(build,wand,1,"None").baseModList:Sum("BASE",nil,"EnergyShield")==360)
    local first = assert(A.change(build,empty,1,iron))
    local double = assert(A.change(build,first,2,iron))
    assert(first.armourData.Armour==53 and double.armourData.Armour==61)
    assert(not A.resize(build,double,1), "Shrinking discarded an occupied socket")
    local swapped = assert(A.change(build,double,1,"Body Rune"))
    assert(swapped.armourData.Armour==53)
    local before,after = A.compare(build,body,swapped,"Body Armour")
    compare(baseline,before)
    assert(after.Life > before.Life and after.Armour > before.Armour)
    compare(baseline,build.calcsTab.mainOutput)
    tab:SetDisplayItem(swapped)
    tab:AddDisplayItem(true)
    frame()
    compare(after,build.calcsTab.mainOutput)
    local saved = assert(build:SaveDB("augments"))
    restore(saved)
    tab = build.itemsTab
    compare(after,build.calcsTab.mainOutput)
    local loaded = itemIn("Body Armour")
    assert(loaded.itemSocketCount==2 and loaded.runes[1]=="Body Rune" and loaded.runes[2]==iron)
    assert(loaded.requirements.level==30 and loaded.requirements.naturalLevel==0)
    local clear = assert(A.change(build,assert(A.change(build,loaded,1,"None")),2,"None"))
    assert(#clear.runeModLines==0 and clear.requirements.level==0)
    tab:SetDisplayItem(clear)
    tab:AddDisplayItem(true)
    frame()
    compare(baseline,build.calcsTab.mainOutput)

    -- Drive the actual native editor, including the dropdown comparison,
    -- confirm that only Save commits, and exercise the stock undo/redo.
    weapon = itemIn("Weapon 1")
    tab:SetDisplayItem(assert(A.clone(weapon)))
    local c = tab.controls
    c.displayItemSocketRuneEdit:SetText("2", true)
    assert(c.displayItemRune2:IsShown() and not c.displayItemRune3:IsShown())
    assert(weapon.itemSocketCount==0)
    for i=1,2 do
        local drop = c["displayItemRune"..i]
        local n,row = find(drop.list,iron)
        assert(n and row.label:find("18",1,true))
        drop.tooltipFunc(new("Tooltip"):Tooltip(),"OUT",n,row)
        drop:SetSel(n)
        assert(tab.displayItem.runes[i]==iron)
    end
    local draft = tab.displayItem
    assert(draft.runeModLines[1].line=="36% increased Physical Damage")
    local start,final = A.compare(build,weapon,draft,"Weapon 1")
    assert(final.CombinedDPS > start.CombinedDPS)
    local single = assert(A.change(build,draft,1,"None"))
    local old, reduced = A.compare(build,draft,single,"Weapon 1")
    assert(reduced.CombinedDPS < old.CombinedDPS and reduced.CombinedDPS > start.CombinedDPS)
    compare(baseline,build.calcsTab.mainOutput)
    tab:AddDisplayItem(true)
    frame()
    compare(final,build.calcsTab.mainOutput)
    tab:Undo()
    build.buildFlag = true -- the native Ctrl+Z handler schedules a full calculation
    frame()
    compare(start,build.calcsTab.mainOutput)
    tab:Redo()
    build.buildFlag = true
    frame()
    compare(final,build.calcsTab.mainOutput)
    restore(assert(build:SaveDB("augments")))
    compare(final,build.calcsTab.mainOutput)
    assert(#itemIn("Weapon 1").runeModLines == 2)
    A.uninstall(build)
    assert(not build.itemsTab.controls.zhAugmentInfo)
    restore(original)
    if output then output("AUGMENTS",checked,"equipped roundtrips, editor, armor, weapon, removal, limits, undo, XML") end
end
