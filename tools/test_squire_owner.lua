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
check(reader.read(build),want)
check(reader.read(build),want)
local function panel()
    local manager=main.pluginManager
    assert(manager:open("squire-dps"))
    local p=manager.byId["squire-dps"].instance
    p.popup.controls.owner:Click()
    assert(p.plan.source=="owner")
    return p
end
local ui=panel()
assert(ui.result and ui.result.wl==21 and ui.result.bl==21)
assert(ui.plan.x.life==player.output.Life and ui.plan.x.heartDmg==7)
assert(not ui.plan.x.near and not ui.plan.x.link and not ui.plan.x.banner and ui.plan.x.bell)
-- Planted on the owner does not imply Squire in range. Toggle it on once.
local D=LoadModule("Adapter/CalcFixes/SquireDamage")
local inRange=copyTable(ui.plan.x)
inRange.banner=true
local gained=assert(D.calc(inRange,ui.gear))
assert(gained.speed==ui.result.speed+30 and math.abs(gained.whirl/ui.result.whirl-1.3)<0.00001)
ui.popup.controls.close:Click()
assert(env==build.calcsTab.mainEnv and build.buildFlag==before.flag and player.output.Life==before.life)
assert(player.mainSkill==before.main and #env.modDB.mods.MinionModifier==before.mods)
assert(focus.explicitModLines==before.lines and before.group==build.mainSocketGroup)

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
static.minion=nil
assert(read(db,{static,fake}).native and not read(db,{static}).native)
check(subset,{found=true,native=true,squireLv=18,gemStr=85,whirlLv=17,bell=false,feeding=false,siege=false,giant=false,inc=0,nearInc=0})
assert(not subset.bellLv and not subset.str and not subset.heartDmg and not subset.linkPct and not subset.bannerPct)
fake.socketGroup.usingSkillSet=2
assert(not read(db,{fake}).found)
fake.socketGroup.usingSkillSet=1
fake.socketGroup.enabled=false
assert(not read(db,{fake}).found)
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
check(fromTree,{found=true,native=false,giant=true,squireLv=20,inc=51,speed=8,critInc=0,
    gainCold=18,gainChaos=28,nearInc=64,str=build.calcsTab.mainOutput.Str})
assert(not fromTree.heartDmg and not fromTree.heartCrit and not fromTree.nearGain)
assert(not fromTree.whirlLv and not fromTree.bellLv and not fromTree.feeding)
local incomplete=panel()
assert(not incomplete.result and not incomplete.popup.controls.apply:IsEnabled())
incomplete.popup.controls.whirlLv:SetText("21",true)
assert(incomplete.result and not incomplete.plan.x.bell)
incomplete.popup.controls.close:Click()
output("SQUIRE_OWNER","active skill group, reflected ring, Life scaling once, presence, banner, link, native guard, isolation")
end
