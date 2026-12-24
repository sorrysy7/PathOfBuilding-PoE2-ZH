-- Synthetic fixtures only. Use original tree nodes, the configuration callback,
-- and the same calculator that drives passive previews and the item browser.
return function(load, switch)
local state=assert(main.zhGains)
assert(state.enabled and state.count==93 and state.charges==3)
-- These three lines are fully parsed by the 0.28 engine. Keep its
-- conditions, without adding a second entry or separate toggle.
for _,line in ipairs({
    "Deal 20% more Damage for 8 seconds when you are Hit by an Enemy when on Low Life",
    "+15 maximum Rage if you've used a Skill that Requires Glory in the past 20 seconds",
    "+1% to Maximum Elemental Resistances while you have a Totem",
}) do
    local mods,extra=modLib.parseMod(line)
    assert(mods and mods[1] and not extra and not state.lines[line],line)
end
assert(not state.controls.conditionZhGlory20 and not state.controls.conditionZhLowHit8)
-- A stale exact-text rule must not inflate the number of supported passives.
local found={}
local function collect(node)
    for _,line in ipairs(node.sd or node.stats or {}) do found[line]=true end
end
for _,node in pairs(build.spec.tree.nodes) do
    collect(node)
    for _,option in pairs(node.options or {}) do collect(option) end
end
for line in pairs(state.lines) do assert(found[line],line) end
local key=state.option
local function frame()
    runCallback("OnFrame")
    assert(not launch.promptMsg, launch.promptMsg)
end
local function fixture(...)
    local gems={}
    for _,id in ipairs({...}) do
        local skill=data.skills[id]
        local gem=data.gems[data.gemForSkill[skill]]
        gems[#gems+1]=('<Gem nameSpec="%s" skillId="%s" gemId="%s" variantId="%s" enabled="true" level="%d" quality="0"/>')
            :format(skill.name,id,gem.gameId,gem.variantId,skill.support and 1 or 18)
    end
    load(([=[<PathOfBuilding2>
  <Build targetVersion="0_1" className="Warrior" level="90" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
  <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">%s</Skill></SkillSet></Skills>
  <Items activeItemSet="1"><Item id="1">
Rarity: NORMAL
Greatsword
Item Level: 80
Implicits: 0
</Item><ItemSet id="1"><Slot name="Weapon 1" itemId="1"/><Slot name="Weapon 1 Swap" itemId="1"/></ItemSet></Items>
</PathOfBuilding2>]=]):format(table.concat(gems)))
    assert(build.calcsTab.mainEnv.player.mainSkill.activeEffect.grantedEffect.id==(...))
end
local function check(name,on)
    local control=assert(build.configTab.varControls[name])
    control.state=on
    control.changeFunc(on)
    frame()
end
local function allocate(id,mode)
    local node=assert(build.spec.nodes[id])
    assert(node.modList[1] and not node.modList[2])
    node.alloc=true
    node.allocMode=mode or 0
    build.spec.allocNodes[id]=node
    build.buildFlag=true
    frame()
end
local function gain(name)
    local skill=build.calcsTab.mainEnv.player.mainSkill
    return skill.skillModList:Sum("BASE",skill.skillCfg,name)
end
local function dps() return build.calcsTab.mainOutput.TotalDPS end
local cold,fire,lightning,physical="DamageGainAsCold","DamageGainAsFire","DamageGainAsLightning","PhysicalDamageGainAsFire"
fixture("EvisceratePlayer")
local control=build.configTab.varControls[key]
assert(not control:IsShown() and not control.state)
check("useFrenzyCharges",true)
local base=dps()
allocate(53835,1)
assert(control:IsShown() and not control.state and gain(cold)==0 and dps()==base)
assert(main.pluginManager:open("calc-fixes"))
main.popups[1].controls.frenzy:Click()
frame()
assert(build.viewMode=="CONFIG" and control:IsShown() and not build.configTab.varControls.usePowerCharges:IsShown())
assert(ZhCN.translate(control:GetProperty("label"))=="本次技能已消耗狂怒球")
check(key,true)
local boosted=dps()
assert(boosted>base and gain(cold)==15 and gain(fire)==0 and gain(lightning)==0)
local calc=build.calcsTab:GetMiscCalculator()
assert(calc({}).TotalDPS==boosted)
assert(calc({removeNodes={[build.spec.nodes[53835]]=true}}).TotalDPS==base)
assert(calc({addNodes={[build.spec.nodes[29530]]=true}}).TotalDPS>boosted)
local weapon2=calc({weaponSet=2}).TotalDPS
check(key,false)
assert(dps()==base and build.calcsTab:GetMiscCalculator()({weaponSet=2}).TotalDPS==weapon2)
check(key,true)
check("useFrenzyCharges",false)
assert(gain(cold)==15) -- the explicit event is independent of remaining charges
local saved=build:SaveDB("config")
assert(saved:find(key,1,true))
load(saved)
assert(build.configTab.varControls[key].state)
allocate(53835)
allocate(29530)
allocate(24344)
assert(gain(cold)==15 and gain(fire)==15 and gain(lightning)==15)
switch(false) frame()
assert(gain(cold)==0 and gain(fire)==0 and gain(lightning)==0 and not build.configTab.varControls[key]:IsShown())
switch(true) frame()
assert(gain(cold)==15 and gain(fire)==15 and gain(lightning)==15)
check(key,false)
allocate(20511)
allocate(44974)
assert(gain(physical)==0 and gain(cold)==0)
check("conditionEmpowered",true)
assert(gain(physical)==15 and gain(cold)==16 and gain(fire)==0 and gain(lightning)==0)
check(key,true)
assert(gain(physical)==15 and gain(cold)==31)
switch(false) frame()
assert(gain(physical)==0 and gain(cold)==0)
switch(true) frame()

-- Holding charges or having a separate consumer cannot enable an ordinary spell.
local function fireball(...)
    fixture("FireballPlayer",...)
    allocate(53835)
    allocate(44974)
    check("useFrenzyCharges",true)
    check("conditionEmpowered",true)
    check(key,true)
    return gain(cold)
end
assert(fireball()==0)
assert(fireball("SupportFerocityPlayer")==15)
assert(fireball("SupportFerocityPlayer","SupportChargeInhibitionPlayer")==0)
local gains=LoadModule("Adapter/CalcFixes/ConditionalGains")
-- Simulate a future native implementation, first in the generated cache,
-- then in the live parser with a stale negative cache entry.
local line=build.spec.nodes[53835].sd[1]
local cache,parse=modLib.parseModCache,modLib.parseMod
local saved=cache[line]
local native={{modLib.createMod(cold,"BASE",15)}}
cache[line]=native
assert(not gains.missing(line) and cache[line]==native)
cache[line]={nil,line.." "}
modLib.parseMod=function(text)
    assert(text==line and not cache[text])
    cache[text]=native
    return native[1]
end
assert(not gains.missing(line) and cache[line]==native)
modLib.parseMod,cache[line]=parse,saved
assert(not gains.install("0.27.0") and not gains.install("0.26.0"))
return state.count
end
