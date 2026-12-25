-- Synthetic builds, no character or account data. Compare an actual target
-- snapshot with F6's manual inputs and the resulting left sidebar estimate.
return function(load,output)
local Live=LoadModule("Adapter/CalcFixes/SquireLive")
if not Live.sync then return output("SQUIRE_COMBAT","legacy manual mode") end
local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local Owner=LoadModule("Adapter/CalcFixes/SquireOwner")
local function gems(...)
    local result={}
    for _,id in ipairs({...}) do
        local skill=assert(data.skills[id],id)
        local gem=assert(data.gems[data.gemForSkill[skill]],id)
        result[#result+1]=('<Gem nameSpec="%s" skillId="%s" gemId="%s" variantId="%s" enabled="true" level="%d" quality="0"/>')
            :format(skill.name,id,gem.gameId,gem.variantId,skill.support and 1 or 20)
    end
    return '<Skill enabled="true" mainActiveSkill="1">'..table.concat(result)..'</Skill>'
end
local function fixture(extra,config)
    local skills=gems("SquireCompanionPlayer","WhirlingAssaultPlayer","TempestBellPlayer","SupportVoranasSiege")
    if extra then skills=skills..gems("HolyflameLinkPlayer")..gems("WarBannerReservationPlayer") end
    load(([=[<PathOfBuilding2>
<Build targetVersion="0_1" className="Duelist" level="98" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
<Skills activeSkillSet="1"><SkillSet id="1">%s</SkillSet></Skills>
<Config activeConfigSet="1"><ConfigSet id="1" title="Default">%s</ConfigSet></Config>
</PathOfBuilding2>]=]):format(skills,config or ""))
    local o=Owner.read(build)
    assert(o.selected and o.siege and o.combat)
    return o
end
local function check(got,want)
    for k,v in pairs(want) do
        assert(got[k]==v,k..": "..tostring(got[k]).." expected "..tostring(v))
    end
end
local configured=[[
<Input name="bannerPlanted" boolean="true"/>
<Input name="linkedToMinion" boolean="true"/>
<Input name="minionBuffOnslaught" boolean="true"/>
<Input name="conditionEnemyIsolated" boolean="true"/>
<Input name="conditionEnemyIntimidated" boolean="true"/>
<Input name="conditionEnemyShocked" boolean="true"/>
<Input name="conditionShockEffect" number="35"/>
<Input name="conditionEnemyCriticalWeakness" boolean="true"/>
<Input name="enemyCriticalWeaknessStacks" number="3"/>
<Input name="enemyFireResist" number="-15"/>
<Input name="enemyColdResist" number="20"/>
<Input name="enemyLightningResist" number="60"/>
<Input name="enemyChaosResist" number="25"/>
<Input name="enemyPhysicalReduction" number="15"/>
<CustomModifierBlock title="Player" enabled="true">
Damage Penetrates 25% Fire Resistance
200% increased Attack Speed
200% increased Damage
</CustomModifierBlock>
]]
local o=fixture(true,configured)
local plan=Plan.example()
plan.fresh=true
Live.bind(plan,o,false)
local x=plan.x
local linked={isolated=true,intimidate=true,shock=35,weakness=3,onslaught=true,
    fireRes=-15,coldRes=20,lightRes=60,chaosRes=25,reduction=15,syncCombat=true}
check(x,linked)
assert(not plan.fresh and not x.link and not x.banner)
assert(Live.available(plan,"link") and Live.available(plan,"banner"))
assert(Live.locked(plan,"res") and Live.locked(plan,"isolated") and not Live.locked(plan,"link"))
local function dps()
    local result=assert(Plan.evaluate(plan,Plan.items(plan,build.itemsTab)))
    return result.total
end
local first=dps()
Live.sync(plan,true)
assert(first==dps())
Live.sync(plan,false)
assert(not Live.locked(plan,"isolated") and not x.fireRes and not x.coldRes and not x.lightRes)
check(x,{isolated=false,intimidate=false,onslaught=false,shock=0,weakness=0,res=0,chaosRes=0,reduction=0})
local base=dps()
assert(first~=base)
x.res,x.shock,x.rage,x.link,x.banner,x.chaosRes=9,5,14,true,true,17
Live.sync(plan,true)
check(x,linked)
assert(x.rage==14 and x.link and x.banner and dps()>first)
local applied=dps()
Live.capture(plan)
Live.bind(plan,o,false)
assert(applied==dps() and plan.x.rage==14)

-- Neither the Knight's own Onslaught nor merely having a banner in a
-- socket grants the Squire a buff. Unchecked judgement calls stay editable.
local plain=fixture(true,'<Input name="buffOnslaught" boolean="true"/>')
Live.bind(plan,plain,false)
assert(not Live.available(plan,"banner") and Live.available(plan,"link"))
assert(not Live.locked(plan,"isolated") and not Live.locked(plan,"shock"))
-- 0.28's default target is a Pinnacle Boss (50% elemental resistance).
check(plan.x,{isolated=false,intimidate=false,onslaught=false,shock=5,res=50,chaosRes=0,rage=14,banner=false,link=true})
local missing=fixture(false,'<Input name="enemyIsBoss" string="None"/>')
Live.bind(plan,missing,false)
assert(plan.x.res==9 and plan.x.chaosRes==17 and not Live.locked(plan,"res"))
assert(not Live.available(plan,"link") and not Live.available(plan,"banner"))
assert(not plan.x.link and not plan.x.banner and plan.manualCombat.link and plan.manualCombat.banner)
Plan.save(build,plan)
plan=assert(Plan.load(build))
assert(plan.x.link and plan.x.banner)
Live.bind(plan,fixture(true,configured),false)
assert(plan.x.link and plan.x.banner and applied==dps())
check(plan.x,linked)

-- Rereading a saved plan should restore manual values, then recompute
-- conditions from the current target. Do not persist inferred resistances.
Plan.save(build,plan)
local loaded=assert(Plan.load(build))
check(loaded.x,{syncCombat=true,isolated=false,intimidate=false,onslaught=false,res=9,shock=5,rage=14,link=true,banner=true})
assert(not loaded.x.fireRes)
build.calcsTab:BuildOutput()
assert(math.abs(build.calcsTab.mainOutput.SquireDPS-applied)<1e-5)
local calc,baseOutput=build.calcsTab:GetMiscCalculator()
assert(math.abs(baseOutput.SquireDPS-applied)<1e-5)
assert(math.abs(calc({},false).SquireDPS-applied)<1e-5)
Live.bind(loaded,Owner.read(build),false)
check(loaded.x,linked)
Live.sync(loaded,false)
check(loaded.x,{syncCombat=false,res=9,shock=5,rage=14})
Live.bind(loaded,o,false)
check(loaded.x,{syncCombat=false,res=9,shock=5,rage=14})
-- Existing saves carry no sync setting. Loading one preserves the original
-- manual scenario, even if the current encounter has a different config.
local snapshot=build.savers.SquirePlan.snapshot
snapshot.syncCombat,snapshot.rage=nil,nil
local legacy=assert(Plan.load(build))
Live.bind(legacy,o,false)
check(legacy.x,{syncCombat=false,res=9,shock=5,rage=0,isolated=false,intimidate=false})

local capped=fixture(false,[[
<Input name="enemyFireResist" number="90"/>
<Input name="enemyColdResist" number="90"/>
<Input name="enemyLightningResist" number="90"/>
<Input name="enemyMaxResist" boolean="true"/>
<Input name="conditionEnemyCriticalWeakness" boolean="true"/>
<Input name="enemyCriticalWeaknessStacks" number="25"/>
]])
Live.bind(plan,capped,false)
check(plan.x,{res=75,weakness=10})
assert(not plan.x.fireRes and not plan.x.coldRes and not plan.x.lightRes)

-- Shock and Intimidate modify the same damage-taken term. Vorana applies
-- separately, once, without inheriting the Knight's own damage increases.
local target=fixture(false,[[
<Input name="enemyIsBoss" string="None"/>
<Input name="conditionEnemyIsolated" boolean="true"/>
<Input name="conditionEnemyIntimidated" boolean="true"/>
<Input name="conditionEnemyShocked" boolean="true"/>
<Input name="conditionShockEffect" number="35"/>
]])
Live.bind(plan,target,true)
local together=dps()
Live.sync(plan,false)
-- The native engine rounds damage components to integers before summing.
assert(math.abs(together/dps()-1.45*1.25)<(Plan.action and 1e-4 or 1e-6))

-- Exercise the actual F6 callbacks, including redisplay after switching
-- modes. The example weapon must be chosen explicitly by the player.
fixture(true,configured)
local manager=main.pluginManager
assert(manager:open("squire-dps"))
local ui=manager.byId["squire-dps"].instance
local function controls() return ui.popup.controls end
local function toggle(key)
    local box=controls()[key]
    assert(box:IsEnabled(),key)
    box.state=not box.state
    box.changeFunc(box.state)
end
assert(not ui.result and not next(ui.items))
controls().reset:Click()
controls().page2:Click()
local c=controls()
assert(c.syncCombat.state and not c.isolated:IsEnabled() and not c.shock:IsEnabled())
assert(not c.res:IsEnabled() and c.res.buf~="0")
check(ui.plan.x,linked)
assert(not c.link.state and not c.banner.state)
assert(math.abs(ui.result.total-first)<1e-5)
toggle("link")
toggle("banner")
assert(math.abs(ui.result.total-applied)<1e-5)
toggle("syncCombat")
assert(controls().res:IsEnabled() and controls().isolated:IsEnabled())
controls().res:SetText("13",true)
toggle("syncCombat")
check(ui.plan.x,linked)
toggle("syncCombat")
assert(ui.plan.x.res==13 and not ui.plan.x.fireRes)
controls().close:Click()
output("SQUIRE_COMBAT","target conditions, split resistances, F6 confirmation, manual fallback, legacy, sidebar and previews")
end
