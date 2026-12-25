-- Disposable XML only. Player-only 200% modifiers must not leak to the
-- Squire. PoB itself performs the opposite-ring reflection.
return function(load,output)
local function gems(...)
    local gems={}
    for _,id in ipairs({...}) do
        local skill=assert(data.skills[id],id)
        local gem=assert(data.gems[data.gemForSkill[skill]],id)
        gems[#gems+1]=('<Gem nameSpec="%s" skillId="%s" gemId="%s" variantId="%s" enabled="true" level="%d" quality="%d"/>')
            :format(skill.name,id,gem.gameId,gem.variantId,skill.support and 1 or id=="WarBannerReservationPlayer" and 19 or id=="SquireCompanionPlayer" and 20 or 21,id=="TempestBellPlayer" and 20 or 0)
    end
    return '<Skill enabled="true" mainActiveSkill="1">'..table.concat(gems)..'</Skill>'
end
local function fixture()
load(([=[<PathOfBuilding2>
<Build targetVersion="0_1" className="Warrior" level="90" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
<Skills activeSkillSet="1"><SkillSet id="1">%s</SkillSet></Skills>
<Items activeItemSet="1">
<Item id="1">
Rarity: RARE
Test
Omen Sceptre
Item Level: 80
Sockets: S
Rune: Idol of the Sycophant
Implicits: 0
Allies in your Presence deal 82%% increased Damage
Allies in your Presence have 15%% increased Attack Speed
Allies in your Presence deal 21 to 33 added Attack Fire Damage
Allies in your Presence deal 3 to 67 added Attack Lightning Damage
</Item>
<Item id="2">
Rarity: UNIQUE
Test
Sacred Focus
Item Level: 80
Implicits: 0
Minions have 2%% increased Critical Hit Chance per 100 of your maximum Life
Minions deal 7%% increased Damage per 100 of your maximum Life
</Item>
<Item id="3">
Rarity: RARE
Test
Sapphire Ring
Item Level: 80
Implicits: 0
Minions deal 32%% increased Damage
Minions have 14%% increased Attack and Cast Speed
Minions have 49%% increased Critical Hit Chance
</Item>
<Item id="4">
Rarity: UNIQUE
Kalandra's Touch
Ring
Item Level: 80
Implicits: 0
Reflects opposite Ring
</Item>
<ItemSet id="1"><Slot name="Weapon 1" itemId="1"/><Slot name="Weapon 2" itemId="2"/>
<Slot name="Ring 1" itemId="3"/><Slot name="Ring 2" itemId="4"/></ItemSet></Items>
<Config activeConfigSet="1"><ConfigSet id="1" title="Default"><Input name="bannerPlanted" boolean="true"/><CustomModifierBlock title="Test" enabled="true">
200%% increased Attack Speed
200%% increased Damage
200%% increased Critical Hit Chance
Companions deal 51%% increased Damage
Companions have 8%% increased Attack Speed
Companions gain 18%% Damage as Extra Cold Damage
Companions gain 28%% Damage as Extra Chaos Damage
Companions gain your Strength
Allies in your Presence deal 64%% increased Damage
Allies in your Presence have 49%% increased Critical Hit Chance
Your Minions are Gigantic
Aura Skills have 20%% increased Magnitudes
</CustomModifierBlock></ConfigSet></Config>
</PathOfBuilding2>]=]):format(gems("SquireCompanionPlayer","WhirlingAssaultPlayer","TempestBellPlayer","SupportFeedingFrenzyPlayerTwo","SupportVoranasSiege")..gems("HolyflameLinkPlayer")..gems("WarBannerReservationPlayer")))
end
fixture()

local reader=LoadModule("Adapter/CalcFixes/SquireOwner")
local function check(got,want)
    for k,v in pairs(want) do
        assert(got[k]==v,k..": "..tostring(got[k]).." expected "..tostring(v))
    end
end
local env=build.calcsTab.mainEnv
local player=env.player
local focus=player.itemList["Weapon 2"]
local before={life=player.output.Life,main=player.mainSkill,mods=#env.modDB.mods.MinionModifier,
    group=build.mainSocketGroup,lines=focus.explicitModLines,flag=build.buildFlag}
local want={
    found=true,native=false,squireLv=20,whirlLv=21,bellLv=21,quality=20,bell=true,gemStr=0,
    life=player.output.Life,str=player.output.Str,feeding=true,giant=true,siege=true,
    inc=115,speed=36,critInc=98,heartDmg=7,heartCrit=2,gainCold=18,gainChaos=28,
    nearInc=146,nearSpeed=15,nearCrit=49,nearFire=27,nearLight=35,nearGain=20,
    linkFire=62.5,linkPct=2,bannerPct=30,
}
assert(env.modDB:Flag(nil,"Condition:BannerPlanted"))
-- The first pass may run the unmodified 1.8.0 installer before applying an update.
local linked=main.pluginManager.byId["squire-dps"].spec.version~="1.0.0"
if linked then assert(reader.read(build).selected) end
check(reader.read(build),want)
check(reader.read(build),want)
local function panel()
    local manager=main.pluginManager
    assert(manager:open("squire-dps"))
    local p=manager.byId["squire-dps"].instance
    -- A new Knight has no Squire equipment until the player chooses it.
    p.popup.controls.reset:Click()
    p.popup.controls.owner:Click()
    assert(p.plan.source=="owner")
    return p
end
local ui=panel()
local engine=ui.result and ui.result.id
if engine then
    -- The staff contributes +5 melee and +1 strike via CalcSetup.
    assert(ui.result.wl==27 and ui.result.bl==26)
else assert(ui.result and ui.result.wl==21 and ui.result.bl==21) end
assert(ui.plan.x.life==player.output.Life and ui.plan.x.heartDmg==7)
assert(not ui.plan.x.near and not ui.plan.x.link and not ui.plan.x.banner and ui.plan.x.bell)
-- Planted on the owner does not imply Squire in range. Toggle it on once.
local D=LoadModule("Adapter/CalcFixes/SquireDamage")
local inRange=copyTable(ui.plan.x)
inRange.banner=true
if engine then
    local plan=copyTable(ui.plan,true)
    plan.x=inRange
    local gained=assert(LoadModule("Adapter/CalcFixes/SquirePlan").evaluate(plan,ui.items))
    -- Native integer rounding of individual damage types precedes crit.
    assert(gained.turn<ui.result.turn and math.abs(gained.whirl/ui.result.whirl-1.3)<0.001)
else
    local gained=assert(D.calc(inRange,ui.gear))
    assert(gained.speed==ui.result.speed+30 and math.abs(gained.whirl/ui.result.whirl-1.3)<0.00001)
end
ui.popup.controls.close:Click()
assert(env==build.calcsTab.mainEnv and build.buildFlag==before.flag and player.output.Life==before.life)
assert(player.mainSkill==before.main and #env.modDB.mods.MinionModifier==before.mods)
assert(focus.explicitModLines==before.lines and before.group==build.mainSocketGroup)

-- Reproduce the cached parent DB used by getMiscCalculator. Config mods
-- stay on its parent, while equipment and each trial allocation are local.
local calcs=require("Modules.CalcBase")
if linked then
local base,cp,ce,cm=calcs.initEnv(build,"CALCULATOR")
calcs.perform(base)
local cache={cachedPlayerDB=cp,cachedEnemyDB=ce,cachedMinionDB=cm}
local function trial(...)
    local adds={}
    for _,id in ipairs({...}) do adds[assert(build.spec.nodes[id])]=true end
    local e=calcs.initEnv(build,"CALCULATOR",{addNodes=adds},cache)
    calcs.perform(e,true)
    assert(e.modDB.parent==cp and cp.mods.MinionModifier and e.modDB.mods.MinionModifier)
    cache.env=e
    cache.accelerate={skills=true,requirementsItems=true,requirementsGems=true}
    return reader.read(build,e)
end
local cachedCount=#cp.mods.MinionModifier
check(trial(),want)
local tree=trial(54036,1928,26945,49088,56489)
check(tree,{inc=135,speed=41,critBonus=15,physInc=30,nearSpeed=15,str=player.output.Str})
-- The Idol counter applies once and must not mutate a shared modifier.
check(trial(56489),{inc=125,speed=36,critBonus=0,physInc=0})
check(trial(56489),{inc=125})
check(trial(),want)
assert(#cp.mods.MinionModifier==cachedCount)
check(reader.read(build),want)
assert(not reader.read(build,{}).found and not reader.native(build,{}))

local function replaceItem(slot,raw)
    local item=new("Item"):Item(raw)
    item:BuildModList()
    local e=calcs.initEnv(build,"CALCULATOR",{repSlotName=slot,repItem=item})
    calcs.perform(e)
    local r=reader.read(build,e)
    assert(e.player.output.Str==r.str and e.player.output.Life==r.life)
    assert(not r.native and not reader.native(build,e) and r.selected)
    return r
end
local sceptre=replaceItem("Weapon 1",[[
Rarity: RARE
Trial
Omen Sceptre
Item Level: 80
Implicits: 0
+3 to Level of all Minion Skills
Allies in your Presence deal 11 to 55 added Attack Physical Damage
Allies in your Presence deal 8 to 22 added Attack Cold Damage
Allies in your Presence deal 4 to 36 added Attack Lightning Damage
Allies in your Presence deal 4 to 44 added Attack Fire Damage
Allies in your Presence deal 3 to 19 added Attack Chaos Damage
Allies in your Presence have 19% increased Critical Damage Bonus
Allies in your Presence have 25% increased Attack Speed
Allies in your Presence have 32% increased Critical Hit Chance
Allies in your Presence deal 66% increased Damage
+75 to Strength
+140 to maximum Life
]])
check(sceptre,{squireLv=23,whirlLv=21,bellLv=21,nearPhys=33,nearCold=15,nearFire=24,nearLight=20,nearChaos=11,
    nearCritBonus=19,nearSpeed=25,nearCrit=81,nearInc=130,str=player.output.Str+75,life=player.output.Life+290})
-- A genuine flat stat can share value and source with a partially parsed
-- Life suffix. Keeping the per-100 bonus must not suppress a distinct line.
local same=replaceItem("Weapon 2",[[
Rarity: UNIQUE
Trial
Sacred Focus
Item Level: 80
Implicits: 0
Minions deal 7% increased Damage per 100 of your maximum Life
Minions have 2% increased Critical Hit Chance per 100 of your maximum Life
Minions deal 7% increased Damage
Minions have 2% increased Critical Hit Chance
]])
check(same,{inc=122,critInc=100,heartDmg=7,heartCrit=2})
local ring=replaceItem("Ring 1",[[
Rarity: RARE
Trial
Sapphire Ring
Item Level: 80
Implicits: 0
Minions have +2% to Critical Hit Chance
Minions deal 6 to 12 additional Attack Physical Damage
Minions have 80% increased Critical Hit Chance
Minions have 20% increased Critical Damage Bonus
Minions have +10% to Critical Damage Bonus
Minions have 12% increased Attack and Cast Speed
Minions deal 8% increased Damage
Minions gain 10% of their Physical Damage as Extra Fire Damage
210% increased Critical Damage Bonus
]])
check(ring,{inc=67,critInc=160,critBase=4,critBonus=40,critBonusBase=20,flatPhys=18,physGainFire=20,speed=32})
-- Life scaling, range-gated flat damage and critical modifiers feed the
-- actual rotation once. The owner's 210% generic critical bonus stays out.
local weapon={weaponType="Quarterstaff",aps=1.6,phys=100,crit=5,critBonusBase=20,critBonusInc=10,critBonus=32}
local x=D.owner(sceptre)
local away=assert(D.calc(x,weapon))
assert(away.steps==14 and away.base==100 and away.inc==115+14*7 and away.bonus==132)
x.near=true
local near=assert(D.calc(x,weapon))
assert(near.base==203 and near.inc==away.inc+130 and near.speed==away.speed+25)
assert(math.abs(near.bonus-120*1.29)<1e-6 and near.total>away.total)
x=D.owner(ring)
local worn=assert(D.calc(x,weapon))
assert(worn.base==118 and worn.bonus==210)
assert(math.abs(worn.crit-9*(1+(160+worn.steps*2)/100))<1e-6)
weapon.maligaro=true
assert(D.calc(x,weapon).bonus==250)
-- The engine stores an implicit 100% multiplier as nil on exact-one rows.
x.bellLv,x.quality=1,0
local lv1=assert(D.calc(x,weapon))
assert(math.abs(lv1.impact-lv1.whirl/1.76)<0.00001)
x.bellLv=15
local lv15=assert(D.calc(x,weapon))
assert(math.abs(lv15.wave-lv15.whirl/1.76)<0.00001)
x.bell,x.bellLv=false,1
assert(D.calc(x,weapon).impactDPS==0)
assert(build.calcsTab.mainEnv==env and player.mainSkill==before.main and before.lines==focus.explicitModLines)
check(reader.read(build),want)

end

-- Only change disposable copies, including when simulating a newer engine.
local function read(db,skills,items)
    return reader.read({calcsTab={mainEnv={modDB=db,weaponSet=1,player={
        output=player.output,activeSkillList=skills,itemList=items,
    }}}})
end
local db=new("ModDB"):ModDB()
db:AddDB(env.modDB)
local function minion(name,n,tag)
    local m=modLib.createMod(name,"INC",n)
    if tag then m[1]=tag end
    db:NewMod("MinionModifier","LIST",{mod=m},focus.modSource)
end
-- If a future engine exposes the banner through ordinary ally rows,
-- these cannot also be counted as permanent stats.
local banner=data.skills.WarBannerPlayer.modSource
local aura=modLib.createMod("Speed","INC",30)
db:NewMod("MinionModifier","LIST",{mod=aura},banner)
local extra=modLib.createMod("Speed","INC",30)
extra.source=banner
db:NewMod("ExtraAura","LIST",{mod=extra},"Other")
minion("Damage",7)
minion("CritChance",2,{type="PerStat",actor="parent",stat="Life",div=100})
minion("Damage",999,{type="Condition",var="FullLife"})
minion("Damage",999,{type="SkillType",skillType=SkillType.Spell})
check(read(db,player.activeSkillList,player.itemList),want)
local fake={activeEffect={level=18,quality=10,grantedEffect=data.skills.SquireCompanionPlayer},
    minion={},socketGroup={enabled=true,usingSkillSet=1,gemList={
        {skillId="WhirlingAssaultPlayer",level=17,reqStr=80},
        {skillId="TempestBellPlayer",enabled=false,level=20},
        {skillId="SupportFeedingFrenzyPlayerTwo",enabled=false},
        {skillId="Other",reqStr=30,reqDex=30},
    }}}
db=new("ModDB"):ModDB()
local subset=read(db,{fake})
local static=copyTable(fake,true)
static.socketGroup=copyTable(fake.socketGroup,true)
static.minion=nil
assert(read(db,{static,fake}).native and not read(db,{static}).native)
check(subset,{found=true,native=true,squireLv=18,gemStr=85,whirlLv=17,bell=false,feeding=false,siege=false,giant=false,inc=0,nearInc=0})
assert(not subset.bellLv and not subset.str and not subset.heartDmg and not subset.linkPct and not subset.bannerPct)
fake.socketGroup.usingSkillSet=2
assert(not read(db,{fake}).found)
fake.socketGroup.usingSkillSet=1
fake.socketGroup.enabled=false
assert(not read(db,{fake}).found)
if linked then
-- A native actor in an unrelated group must not hide the selected estimate.
local alternate={weaponSet=1,modDB=db,player={output=player.output,mainSkill=static,activeSkillList={static,fake}}}
check(reader.read(build,alternate),{native=false,selected=true,found=true})
assert(not reader.native(build,alternate))
fake.socketGroup.enabled=true
alternate.player.mainSkill=fake
assert(reader.native(build,alternate))
alternate.player.mainSkill=static
assert(not reader.native(build,alternate))
static.socketGroup.set2=true
alternate.weaponSet=2
assert(reader.read(build,alternate).selected)
static.socketGroup.set2=false
assert(not reader.read(build,alternate).found)
-- Choose a non-first group by its summon or either attack. The main build
-- and every other group must retain their own levels between previews.
local other=gems("SquireCompanionPlayer","WhirlingAssaultPlayer","TempestBellPlayer")
    :gsub('level="21"','level="16"'):gsub('level="20"','level="15"')
for index=1,3 do
    local second=other:gsub('mainActiveSkill="1"','mainActiveSkill="'..index..'"')
    load(([=[<PathOfBuilding2>
<Build targetVersion="0_1" className="Duelist" level="98" mainSocketGroup="2" characterLevelAutoMode="false" viewMode="TREE"/>
<Skills activeSkillSet="1"><SkillSet id="1">%s</SkillSet></Skills>
</PathOfBuilding2>]=]):format(gems("SquireCompanionPlayer","WhirlingAssaultPlayer")..second))
    check(reader.read(build),{selected=true,squireLv=15,whirlLv=16,bellLv=16})
    local e=calcs.initEnv(build,"CALCULATOR",{mainSocketGroup=1})
    calcs.perform(e,true)
    check(reader.read(build,e),{selected=true,squireLv=20,whirlLv=21,bell=false})
    check(reader.read(build),{selected=true,squireLv=15,whirlLv=16,bellLv=16})
end
end
local missing=reader.read({})
assert(not missing.found and not missing.life and #missing.notes>0)
load(([=[<PathOfBuilding2>
<Build targetVersion="0_1" className="Duelist" level="98" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
<Skills activeSkillSet="1"><SkillSet id="1">%s</SkillSet></Skills>
</PathOfBuilding2>]=]):format(gems("FireballPlayer")))
assert(not reader.read(build).found)
for _,id in ipairs({52006,8791,15395,30910,34702,39495,28142,44684,3665,20766,32185,52568,28414,43064,62096,63192,47853,10305,14761,45586,46365}) do
    local node=assert(build.spec.nodes[id],tostring(id))
    node.alloc=true
    node.allocMode=0
    build.spec.allocNodes[id]=node
end
build.buildFlag=true
runCallback("OnFrame")
assert(not launch.promptMsg,launch.promptMsg)
local fromTree=reader.read(build)
if linked then assert(fromTree.selected==false) end
check(fromTree,{found=true,native=false,giant=true,squireLv=20,inc=51,speed=8,critInc=0,
    gainCold=18,gainChaos=28,nearInc=64,str=build.calcsTab.mainOutput.Str})
assert(not fromTree.heartDmg and not fromTree.heartCrit and not fromTree.nearGain)
assert(not fromTree.whirlLv and not fromTree.bellLv and not fromTree.feeding)
local incomplete=panel()
assert(not incomplete.result and not incomplete.popup.controls.apply:IsEnabled())
incomplete.popup.controls.whirlLv:SetText("21",true)
assert(incomplete.result and not incomplete.plan.x.bell)
incomplete.popup.controls.close:Click()
if not linked then return output("SQUIRE_OWNER","legacy owner snapshot") end
-- Two gated passives from The Unseen Path. Allied cast speed must not
-- duplicate the attack bonus, and only elemental base damage gains chaos.
for _,id in ipairs({5571,49543,53910}) do
    local node=assert(build.spec.nodes[id])
    node.alloc,node.allocMode=true,0
    build.spec.allocNodes[id]=node
end
build.buildFlag=true
runCallback("OnFrame")
local gated=reader.read(build)
check(gated,{nearSpeed=6,elemGainChaos=20})
local mixed={weaponType="Quarterstaff",aps=1.6,phys=100,cold=50}
local unlocked=D.owner(gated)
unlocked.bell=false
unlocked.gainCold,unlocked.gainChaos=0,0
local elemental=assert(D.calc(unlocked,mixed))
unlocked.elemGainChaos=0
local normal=assert(D.calc(unlocked,mixed))
assert(math.abs(elemental.total/normal.total-160/150)<1e-6)
output("SQUIRE_OWNER","selection, parent DB, trial gear, mirrored ring, Life, strength, crit, ally range, banner, native guard, isolation")
end
