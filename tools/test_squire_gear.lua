-- Run in the localized headless harness with real Item.lua parsing.
return function(load, output)
    local Gear = LoadModule("Adapter/CalcFixes/SquireGear")
    local function check(gear, expected)
        for key, want in pairs(expected) do
            local got = gear[key]
            assert(got == want or type(got) == "number" and type(want) == "number" and math.abs(got-want) < 0.00001,
                key.." expected "..tostring(want).." got "..tostring(got))
        end
    end
    local function parse(raw)
        local item = new("Item"):Item(raw)
        assert(item.base, raw)
        return item
    end
    local items = {}
    for key, raw in pairs(LoadModule("Adapter/CalcFixes/SquireExample")) do items[key] = parse(raw) end
    local staff = items["Weapon 1"]
    local panel = staff.weaponData[1]
    local expected = {phys=86.5, fire=137, light=161.5, cold=0, chaos=0, aps=1.60, crit=18.20,
        str=185, inc=0, ele=115, speed=5, critInc=23, critBonus=0, gain=20, melee=5, strike=1,
        iron=true, crown=true, maligaro=true, accuracy=175}
    check(Gear.read(items), expected)
    check(panel, {PhysicalMin=65, PhysicalMax=108, FireMin=94, FireMax=180, LightningMin=12,
        LightningMax=311, TotalDPS=616, AttackRate=1.60, CritChance=18.20})
    check(Gear.read({}), {phys=0, str=0, crit=0, aps=0, melee=0, strike=0, gain=0,
        maligaro=false, crown=false, iron=false})
    if LoadModule("Adapter/CalcFixes/SquirePlan").empty then
        check(Gear.read({}),{finalityPerCombo=0,rageOnHit=0})
        local base=[[Rarity: UNIQUE
Duality
Runemastered Warding Quarterstaff
Implicits: 0
250% increased Physical Damage
20% increased Attack Speed
]]
        local finality="Gain Finality for 0.5 seconds per Combo expended when using Skills"
        local guard="Gain 800 Guard for 0.5 seconds per Combo expended when using Skills"
        local glove=[[Rarity: RARE
Test
Fine Bracers
Implicits: 0
Gain 1 Rage on Melee Hit]]
        local test={["Weapon 1"]=parse(base..guard),Gloves=parse(glove.." while a Buried Blade is in your Presence")}
        check(Gear.read(test),{finalityPerCombo=0,rageOnHit=0})
        test["Weapon 1"],test.Gloves=parse(base..finality.."\n"..guard),parse(glove)
        check(Gear.read(test),{finalityPerCombo=0.5,rageOnHit=1})
        test["Weapon 1"]=parse(base..finality.." "..guard)
        check(Gear.read(test),{finalityPerCombo=0.5,rageOnHit=1})
        test["Weapon 1"]=parse(base..finality:gsub("0%.5","0.4"))
        check(Gear.read(test),{finalityPerCombo=0.4,rageOnHit=1})
        test.Gloves=parse(glove:gsub("Gain 1","{range:0.5}Gain (1-3)").."\n-10 to Maximum Rage")
        check(Gear.read(test),{rageOnHit=2,maxRageBonus=-10})
        for _,item in pairs(test) do
            for _,line in ipairs(item.explicitModLines) do line.disabled=true end
            item:BuildModList()
        end
        check(Gear.read(test),{finalityPerCombo=0,rageOnHit=0})
    end
    local gloves = parse([[Rarity: RARE
Test
Fine Bracers
Implicits: 0
Adds 20 to 40 Physical Damage to Attacks
Adds 9 to 15 Fire Damage to Attacks
Adds 2 to 11 Cold Damage to Attacks
Adds 2 to 7 Lightning Damage to Attacks
Adds 6 to 12 Chaos Damage to Attacks
Adds 18 to 92 Cold Damage to Spells
15% increased Attack Speed
20% increased Cast Speed
25% increased Attack Speed while on Full Mana
35% increased Damage with Melee Skills
10% increased Damage with Quarterstaves
15% increased Damage with Swords
24% increased Spell Damage
20% increased Projectile Damage
20% increased Attributes
+10 to all Attributes
+10 to Strength and Dexterity
+2 to Level of all Attack Skills
+1 to Level of all Skills with a Strength requirement
+1 to Level of all Skills with a Dexterity requirement
+1 to Level of all Spell Skills
+2% to Critical Hit Chance
+20% to Critical Damage Bonus
15% increased Critical Damage Bonus
25% increased Physical Damage
Attacks Gain 5% of Damage as Extra Cold Damage
Gain 10% of Physical Damage as Extra Damage of a random Element]])
    local custom = {["Weapon 1"]=staff, Gloves=gloves, ["Weapon 2"]=staff}
    check(Gear.read(custom), {phys=116.5, fire=149, light=166, cold=6.5, chaos=9, speed=15,
        aps=1.60, crit=18.20, str=20, strInc=20, melee=8, strike=1, inc=45, ele=115, spell=24,
        critBase=2, critBonus=38, critBonusBase=20, critBonusInc=15, gain=20, gainCold=5,
        gainPhysAsRandom=10, physInc=25, iron=false, crown=false, maligaro=false, offhandIgnored=true})
    local function club(accuracy)
        return parse("Rarity: RARE\nTest\nWooden Club\nImplicits: 0\n+"..accuracy.." to Accuracy Rating\n+12 to Strength")
    end
    local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
    local weapon = club(100)
    local caster = parse("Rarity: NORMAL\nAshen Staff\nImplicits: 0")
    assert(Plan.accept(staff,"Weapon 1") and not Plan.accept(caster,"Weapon 1"))
    local shield
    for _,base in ipairs({"Splintered Tower Shield","Hardwood Targe","Leather Buckler","Blazon Crest Shield"}) do
        shield=parse("Rarity: RARE\nTest\n"..base.."\nImplicits: 0\n+20 to Strength")
        assert(Plan.accept(shield,"Weapon 2",weapon) and not Plan.accept(shield,"Weapon 2",staff),base)
        check(Gear.read({["Weapon 1"]=weapon, ["Weapon 2"]=shield}), {str=32, accuracy=100})
    end
    check(Gear.read({["Weapon 1"]=weapon, ["Weapon 2"]=club(300)}), {str=24, accuracy=100})
    check(Gear.read({["Weapon 1"]=staff, ["Weapon 2"]=shield}), {str=0, offhandIgnored=true})
    check(Gear.read({["Weapon 1"]=gloves, Boots=gloves}), {aps=0, str=0, phys=0})
    -- The player might have cached Bonded modifiers. Nothing should be
    -- recomputed on the original item, even for repeated comparisons.
    staff:GetActiveModListForSlotNum(1, true)
    local before, mods = staff.weaponData[1], staff.slotModList[1]
    check(Gear.read(items), expected)
    assert(staff.activeBondedState == "all" and staff.weaponData[1] == before and staff.slotModList[1] == mods)
    local body = items["Body Armour"]
    for _, line in ipairs(body.explicitModLines) do
        if line.line == "Iron Will" then line.disabled = true end
    end
    body:BuildModList()
    check(Gear.read(items), {iron=false, crown=true, maligaro=true, str=185})
    output("SQUIRE_GEAR", "616 weapon DPS, local stats once, globals, gems, unique effects, player isolation")
end
