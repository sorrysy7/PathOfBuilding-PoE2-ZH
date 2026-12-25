-- Synthetic Knight. A default attack must not hide the only supported
-- Squire group. The same five slots are evaluated in F6, sidebar and trials.
return function(load,output)
local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local Damage=LoadModule("Adapter/CalcFixes/SquireDamage")
local Import=LoadModule("Adapter/CalcFixes/SquireImport")
local Owner=LoadModule("Adapter/CalcFixes/SquireOwner")
local Gear=LoadModule("Adapter/CalcFixes/SquireGear")
local function gem(id,corrupt)
    local skill=assert(data.skills[id])
    local g=assert(data.gems[data.gemForSkill[skill]])
    return ('<Gem nameSpec="%s" skillId="%s" gemId="%s" variantId="%s" enabled="true" level="%d" quality="0" corruptLevel="%d"/>')
        :format(skill.name,id,g.gameId,g.variantId,skill.support and 1 or 20,corrupt or 0)
end
local gems=gem("SquireCompanionPlayer")..gem("TempestBellPlayer",1)..gem("WhirlingAssaultPlayer",1)
    ..gem("SupportAncestralCallPlayerTwo")..gem("SupportRagePlayerThree")..gem("SupportFeedingFrenzyPlayerTwo")
load(([=[<PathOfBuilding2>
<Build targetVersion="0_1" className="Duelist" level="95" mainSocketGroup="1" characterLevelAutoMode="false"/>
<Skills activeSkillSet="1"><SkillSet id="1">
<Skill enabled="true" mainActiveSkill="1">%s</Skill>
<Skill enabled="true" mainActiveSkill="1">%s</Skill>
</SkillSet></Skills><Items activeItemSet="1">
<Item id="1">
Rarity: Rare
Test Shield
Splintered Tower Shield
Implicits: 0
</Item><ItemSet id="1"><Slot name="Weapon 2" itemId="1"/></ItemSet>
</Items></PathOfBuilding2>]=]):format(gem("FireballPlayer"),gems))
local function frame()
    runCallback("OnFrame")
    assert(not launch.promptMsg,launch.promptMsg)
    return build.calcsTab.mainOutput
end
local function eq(got,want)
    assert(got and math.abs(got-want)<1e-5,tostring(got).." expected "..tostring(want))
end
local fireball,shield,squire
for i,group in ipairs(build.skillsTab.socketGroupList) do
    if group.source=="Default Attack" then shield=i
    elseif group.gemList[1].skillId=="FireballPlayer" then fireball=i
    elseif group.gemList[1].skillId=="SquireCompanionPlayer" then squire=i end
end
assert(fireball and shield and squire)
build.mainSocketGroup=fireball
build.buildFlag=true
frame()
Import.finish(build)
assert(build.mainSocketGroup==fireball and not frame().SquireActive and not Plan.load(build))
build.mainSocketGroup=shield
build.buildFlag=true
frame()
Import.finish(build)
assert(build.mainSocketGroup==squire and frame().SquireNote:find("F6") and not Plan.load(build))
build.mainSocketGroup=fireball
build.buildFlag=true
assert(not frame().SquireActive)
local owner=Owner.read(build)
assert(owner.gemStr==100 and owner.gemDex==50 and owner.gemInt==100 and owner.rageSupport)
assert(owner.squireLv==20 and owner.bellLv==21 and owner.whirlLv==21)
assert(not owner.str and not owner.dex and not owner.int)
local raw=[[Rarity: Unique
Pillar of the Caged God
Runemastered Long Quarterstaff
Implicits: 0
1% increased Attack Speed per 10 Dexterity
10% increased Weapon Damage per 10 Strength

Rarity: Unique
Black Sun Crest
Wrapped Greathelm
Sockets: S S
Rune: Greater Robust Rune
Rune: Greater Robust Rune
Implicits: 1
{enchant}{rune}+24 to Strength
15% increased Strength
15% increased Dexterity
14% increased Intelligence

Rarity: Unique
The Coming Calamity
Heroic Armour
Implicits: 0
Enemies in your Presence have no Elemental Resistances

Rarity: Unique
Hand of Wisdom and Action
Spiral Wraps
--------
Sockets: S
--------
Item Level: 80
--------
Gain 1% of Damage as Extra Damage of a random Element per
Rune Socketed in Equipped Items (rune)
--------
+19 to Dexterity
+26 to Intelligence
1% increased Attack Speed per 20 Dexterity
Adds 1 to 12 Lightning Damage to Attacks per 20 Intelligence

Rarity: Rare
Test Boots
Secured Leggings
Implicits: 0
+30 to Intelligence
Adds 1 to 48 Lightning damage to Attacks]]
local m=main.pluginManager
assert(m:open("squire-dps"))
local ui=m.byId["squire-dps"].instance
local function c()
    ui.popup:Draw({x=0,y=0,width=1600,height=960})
    return ui.popup.controls
end
local saved=Paste
Paste=function() return raw end
c().pasteGear:Click()
Paste=saved
local g=ui.gear
assert(g.noEleRes and g.runeGain==1 and g.runes==3 and g.gain==0)
assert(g.cold==56.5 and g.phys==0 and g.light==24.5)
local x=copyTable(ui.plan.x,true)
x.str,x.squireLv,x.res=723,23,50
local function run() return assert(Damage.calc(x,g)) end
local r=run()
assert(r.str==1133 and r.dex==238 and r.int==335)
assert(r.scaled.inc==1130 and r.scaled.speed==34 and r.scaled.light==104)
assert(r.runeGain==3 and r.noEleRes and r.rageSpeed==10 and r.rage==0)
eq(r.base,56.5+24.5+104)
eq(r.whirl,r.base*1.03*12.3*1.1*1.4*1.35*1.76)
x.str=720
assert(run().scaled.inc==1120)
x.str,x.int=723,1
assert(run().scaled.light==104)
x.int=5
assert(run().scaled.light==110.5)
x.int=0
x.enemyNear=false
eq(run().total,r.total/2)
x.enemyNear,x.near=true,false
eq(run().total,r.total)
x.rage=30
local full=run()
assert(full.rage==30 and full.rageSpeed==0 and full.speed==r.speed-10)
eq(full.whirl,r.whirl*1.3)
x.rageSupport=false
assert(not run().canGainRage and run().rage==0)
c().page2:Click()
assert(c().enemyNear:IsShown() and c().rage:IsEnabled())
c().page4:Click()
local dps=ui.result.total
c().apply:Click()
c().close:Click()
eq(frame().SquireDPS,dps)
assert(build.mainSocketGroup==squire)
local bytes=assert(build:SaveDB("code"))
load(bytes)
eq(frame().SquireDPS,dps)
local calc,base=build.calcsTab:GetMiscCalculator()
eq(base.SquireDPS,dps)
eq(calc({},false).SquireDPS,dps)
local items=Plan.items(Plan.load(build),build.itemsTab)
items.Helmet.runes[1],items.Helmet.runes[2]="None","Hayoxi's Soul Core of Heatproofing"
assert(Gear.read(items).runes==1)
items["Body Armour"]=nil
assert(not Gear.read(items).noEleRes)
load((bytes:gsub('enemyNear="true"','')))
eq(frame().SquireDPS,dps)
local o=Owner.read(build)
local sg=build.skillsTab.socketGroupList[build.mainSocketGroup]
sg.gemList[5].enabled=false
sg.gemList[2].corruptLevel=-1
local without=Owner.read(build)
assert(not without.rageSupport and without.gemStr==o.gemStr-50 and without.bellLv==19)
output("SQUIRE_ATTRIBUTES","selection, corrupt levels, gem stats, per-stat brackets, chest range, runes, Rage III and reload")
end
