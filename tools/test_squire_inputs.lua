-- Synthetic socket groups and disposable native inventory only. No account,
-- shared build or external service is needed for input regression tests.
return function(load,output)
local Owner=LoadModule("Adapter/CalcFixes/SquireOwner")
local Skills=LoadModule("Adapter/CalcFixes/SquireSkills")
local PasteGear=LoadModule("Adapter/CalcFixes/SquirePaste")
local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local Gear=LoadModule("Adapter/CalcFixes/SquireGear")
local Live=LoadModule("Adapter/CalcFixes/SquireLive")
local function gem(id,corrupt,quality,disabled)
    local ge=assert(data.skills[id],id)
    local def=assert(data.gems[data.gemForSkill[ge]],id)
    return ('<Gem nameSpec="%s" skillId="%s" gemId="%s" variantId="%s" enabled="%s" level="%d" quality="%d" corruptLevel="%d"/>')
        :format(ge.name,id,def.gameId,def.variantId,disabled and "false" or "true",ge.support and 1 or 20,quality or 0,corrupt or 0)
end
local function read(index,list)
    load(([=[<PathOfBuilding2>
<Build targetVersion="0_1" className="Duelist" level="95" mainSocketGroup="1" characterLevelAutoMode="false"/>
<Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="%d">%s%s</Skill></SkillSet></Skills>
</PathOfBuilding2>]=]):format(index,gem("SquireCompanionPlayer"),list))
    local owner=Owner.read(build)
    assert(owner.build==build and owner.found and owner.selected)
    return owner
end
local sockets=gem("SunderPlayer",1,20)..gem("SupportXophsPyrePlayer")..gem("SupportStoicismPlayerTwo")
    ..gem("MoltenForgeFallPlayer",0,15)..gem("SupportRapidAttacksPlayerTwo")
local owner=read(2,sockets)
local a,b=owner.skills[1],owner.skills[2]
assert(#owner.skills==2 and #owner.supports==3 and not owner.whirlLv and not owner.bellLv)
assert(a.id=="SunderPlayer" and a.level==21 and a.quality==20 and a.index==2 and owner.selectedId==a.id)
assert(b.id=="MoltenForgeFallPlayer" and b.level==20 and b.quality==15 and b.index==5)
assert(a.gem.level==20 and a.gem.corruptLevel==1 and a.grantedEffect==data.skills[a.id])
assert(owner.gemStr==200 and owner.gemDex==50 and owner.gemInt==0)
assert(Skills.proxyAllows(owner.supports[1],a) and Skills.proxyAllows(owner.supports[3],b))
assert(owner.supports[2].unsupported and not Skills.proxyAllows(owner.supports[2],a))
assert(Skills.entry({skillId="SupportAncestralCallPlayerTwo"}).unsupported)
-- A proxy token inside a conditional exclusion is not a blanket ban.
local conditional=Skills.entry({grantedEffect={support=true,id="test",excludeSkillTypes={
    SkillType.UsedByProxy,SkillType.Slam,SkillType.NOT,SkillType.AND}}})
assert(not conditional.unsupported and Skills.proxyAllows(conditional,a))
local daggerSkill=Skills.entry({skillId="ShadowAssaultPlayer"})
assert(not Skills.proxyAllows(conditional,daggerSkill) and not a.grantedEffect.skillTypes[SkillType.UsedByProxy])
assert(read(3,sockets).selectedId==b.id)
local alternate=read(1,gem("ShadowAssaultPlayer",-1,17)..gem("WhirlingAssaultPlayer",0,0,true)
    ..gem("SupportRapidAttacksPlayerTwo")..gem("SupportRagePlayerThree",0,0,true))
assert(not alternate.selectedId and not alternate.rageSupport and not alternate.whirlLv)
assert(#alternate.skills==1 and alternate.skills[1].level==19 and alternate.skills[1].quality==17)
assert(#alternate.supports==1 and alternate.supports[1].id=="SupportRapidAttacksPlayerTwo")
assert(not Skills.entry({skillId="unknown"}) and not Skills.entry({skillId="SquireCompanionPlayer"}))
for _,id in ipairs({"FireballPlayer","InfernalCryPlayer","SnipersMarkPlayer","MeleeDaggerPlayer"}) do
    assert(Skills.entry({skillId=id}).unsupported,id)
end

local function raw(base,str)
    return "Rarity: RARE\nTest\n"..base.."\nImplicits: 0\n+"..(str or 10).." to Strength"
end
local function item(base) return new("Item"):Item(raw(base)) end
local function hands(main,off) return {["Weapon 1"]=main,["Weapon 2"]=off} end
local dagger,mace,sword=item("Glass Shank"),item("Morning Star"),item("Shortsword")
local shield=item("Splintered Tower Shield")
local staff=Plan.sample("Weapon 1")
local function fits(id,main,off)
    local ok,why=Skills.fits(Skills.entry({skillId=id}),hands(main,off))
    assert(ok or type(why)=="string" and #why>0)
    return ok
end
assert(fits("SunderPlayer",mace) and fits("MoltenForgeFallPlayer",mace,shield))
assert(not fits("SunderPlayer",mace,dagger) and not fits("SunderPlayer",staff))
assert(fits("ShadowAssaultPlayer",dagger) and not fits("ShadowAssaultPlayer",mace))
assert(fits("WhirlingAssaultPlayer",staff) and not fits("WhirlingAssaultPlayer",staff,shield))
assert(fits("ShieldChargePlayer",mace,shield) and not fits("ShieldChargePlayer",mace))
assert(fits("DuplicityPlayer",dagger,item("Leather Buckler")) and not fits("DuplicityPlayer",dagger))
assert(not fits("CyclonePlayer",sword) and fits("CyclonePlayer",sword,item("Shortsword")))
assert(fits("CyclonePlayer",item("Corroded Longsword")) and not fits("GladiatorsProwessPlayer",sword))
assert(not Plan.accept(item("Hardwood Spear"),"Weapon 2",mace) and not Plan.accept(mace,"Weapon 2",mace))
for _,case in ipairs({{"Alpha Talisman","BearFuryOfTheMountainPlayer"},{"Alloy Crossbow","KineticOverloadPlayer"}}) do
    local blocked=item(case[1])
    assert(blocked.base and not Plan.accept(blocked,"Weapon 1") and not Plan.accept(blocked,"Weapon 2",mace))
    assert(Skills.entry({skillId=case[2]}).unsupported and not fits(case[2],blocked))
end

-- A corrupted off-hand implicit is a valid source of Rage. A conditional
-- line or inactive off hand must not unlock the manual stack setting.
local function offhand(line)
    return new("Item"):Item("Rarity: RARE\nTest\nMorning Star\nImplicits: 1\n"..line.."\nCorrupted")
end
local granted=offhand("Grants 1 Rage on Hit")
local armed=hands(mace,granted)
assert(Gear.read(armed).rageOnHit==1 and Gear.read(hands(staff,granted)).rageOnHit==0)
assert(Gear.read(hands(mace,offhand("Gain 2 Rage on Hit"))).rageOnHit==2)
assert(Gear.read(hands(mace,offhand("Gain 2 Rage on Hit per Enemy Power"))).rageOnHit==0)
local ragePlan=Plan.empty()
Live.bind(ragePlan,read(2,sockets),true)
local baseline=assert(Plan.evaluate(ragePlan,armed))
ragePlan.x.rage=30
local full=assert(Plan.evaluate(ragePlan,armed))
assert(baseline.rage==0 and full.rage==30 and full.total>baseline.total)
assert(Plan.evaluate(ragePlan,hands(mace)).rage==0)
local baseSpeed
for _,id in ipairs({"SupportRagePlayer","SupportRagePlayerTwo","SupportRagePlayerThree"}) do
    local source=read(2,gem("SunderPlayer")..gem(id))
    assert(source.rageSupport,id)
    Live.bind(ragePlan,source,true)
    local zero=assert(Plan.evaluate(ragePlan,hands(mace)))
    ragePlan.x.rage=30
    local maxed=assert(Plan.evaluate(ragePlan,hands(mace)))
    baseSpeed=baseSpeed or zero.speed
    assert(zero.rage==0 and maxed.rage==30 and maxed.speed==baseSpeed,id)
    if id=="SupportRagePlayerThree" then assert(zero.speed>baseSpeed)
    else assert(zero.speed==baseSpeed) end
end

local tab=build.itemsTab
local knight=tab.slots["Weapon 1"].selItemId
local first,second=raw("Morning Star",19),raw("Morning Star",23)
local function pair(plan)
    local items,missing=Plan.items(plan,tab)
    local main,off=items["Weapon 1"],items["Weapon 2"]
    assert(not missing and main and off and main.id~=off.id and Skills.fits(a,items))
    return main,off
end
for _,batch in ipairs({true,false}) do
    local plan=Plan.empty()
    local n=#tab.itemOrderList
    for i=1,2 do
        if batch then
            assert(PasteGear.add(plan,tab,first.."\n\n"..second)==2)
        else
            assert(PasteGear.add(plan,tab,first)==1)
            assert(PasteGear.add(plan,tab,second)==1)
        end
        local main,off=pair(plan)
        assert(main:BuildRaw():find("+19 to Strength",1,true) and off:BuildRaw():find("+23 to Strength",1,true))
        assert(#tab.itemOrderList==n+2 and tab.slots["Weapon 1"].selItemId==knight)
    end
    assert(not PasteGear.add(plan,tab,first.."\n"..second.."\n"..first))
    assert(not PasteGear.add(plan,tab,first.."\n"..raw("Hardwood Spear")))
    assert(#tab.itemOrderList==n+2 and pair(plan))
    assert(PasteGear.add(plan,tab,raw("Aeonic Quarterstaff"))==1 and plan.refs["Weapon 2"]==0)
end
local plan=Plan.empty()
local six=table.concat({first,first,raw("Wrapped Greathelm"),raw("Heroic Armour"),raw("Fine Bracers"),raw("Secured Leggings")},"\n")
assert(PasteGear.add(plan,tab,six)==6)
pair(plan)
for _,slot in ipairs(Plan.slots) do assert(plan.refs[slot]>0) end
Plan.save(build,plan)
load(build:SaveDB("code"))
tab=build.itemsTab
pair(assert(Plan.load(build)))
output("SQUIRE_INPUTS","socket groups, proxy exclusions, corruption, dagger / dual / shield / staff, off-hand Rage, six-slot and single paste, save and reload")
end
