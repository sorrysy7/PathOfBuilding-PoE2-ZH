-- Run on disposable builds only. Exercise the same active skills used by the
-- tree, sidebar, Calcs page and equipment calculator, including hot toggles.
return function(load, switch)
local rules=LoadModule("Adapter/CalcFixes/Rules")
local manager=main.pluginManager
local entry=manager.byId["calc-fixes"]
local function equal(a,b) return math.abs(a-b)<1e-6 end
local function frame()
    runCallback("OnFrame")
    assert(not launch.promptMsg and not entry.failed,entry.lastError)
end
local function toggle(on)
    switch(on)
    frame()
    assert(manager:enabled("calc-fixes")==on)
end
local function fixture(id,index,base,mod)
    local skill=data.skills[id]
    local gem=data.gems[data.gemForSkill[skill]]
    local src=([=[<PathOfBuilding2>
  <Build targetVersion="0_1" className="Warrior" level="90" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
  <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1"><Gem nameSpec="%s" skillId="%s" gemId="%s" variantId="%s" enabled="true" level="18" quality="0"><StatSetIndex grantedEffect="%s" index="%d"/><StatSetCalcsIndex grantedEffect="%s" index="%d"/></Gem></Skill></SkillSet></Skills>
  <Items activeItemSet="1"><Item id="1">
Rarity: NORMAL
%s
Item Level: 80
Implicits: 0
</Item><ItemSet id="1"><Slot name="Weapon 1" itemId="1"/></ItemSet></Items>
  <Config activeConfigSet="1"><ConfigSet id="1" title="Default"><CustomModifierBlock title="Test" enabled="true">%s</CustomModifierBlock></ConfigSet></Config>
</PathOfBuilding2>]=]):format(skill.name,id,gem.gameId,gem.variantId,id,index,id,index,base,mod or "")
    local off=({MeleeDaggerDaggerPlayer="Glass Shank",GladiatorsProwessPlayer="Shortsword",MeleeSwordSwordPlayer="Shortsword",MeleeSwordShieldPlayer="Splintered Tower Shield"})[id]
    if off then
        src=src:gsub('</Item>', '</Item><Item id="2">\nRarity: NORMAL\n'..off..'\nItem Level: 80\nImplicits: 0\n</Item>'):gsub('</ItemSet>', '<Slot name="Weapon 2" itemId="2"/></ItemSet>')
    end
    load(src)
    local e=build.calcsTab.mainEnv
    local s=e.player.mainSkill
    assert(s.activeEffect.grantedEffect.id==id,"wrong gem: "..s.activeEffect.grantedEffect.id)
    assert(s.activeEffect.statSet.index==index,"wrong part")
    assert(not s.disableReason,s.disableReason)
    local out=build.calcsTab.mainOutput
    return out.TotalDPS or 0,bit.band(s.skillCfg.flags,ModFlag.Melee)
end
local function probe(id,index,base,expected)
    local before,flag=fixture(id,index,base)
    local inc,on=fixture(id,index,base,"20% increased Melee Damage")
    assert(before>0 and flag==on,id)
    local tab=build.calcsTab
    local calc=tab:GetMiscCalculator()
    assert(equal(calc({}).TotalDPS,inc),id.." inconsistent calculator")
    toggle(false)
    local raw=tab.mainOutput.TotalDPS
    toggle(true)
    assert(equal(tab.mainOutput.TotalDPS,inc),id.." toggle")
    if expected=="already" then
        assert(flag~=0 and inc>before and equal(inc,raw),id.." native")
    else
        assert(flag==0 and equal(inc,before) and equal(inc,raw),id.." unrelated")
    end
end
local count=0
for _,rule in ipairs(rules.list) do
    local id=rule[1]
    local t=data.skills[id].weaponTypes
    local base=t.Dagger and "Glass Shank" or t["Two Hand Sword"] and "Greatsword" or "Shortsword"
    if id=="GladiatorsProwessPlayer" or id=="MeleeSwordSwordPlayer" then base="Shortsword" end
    for index=1,#rule-2 do
        assert(not entry.instance.targets[id] and data.skills[id].statSets[index].baseFlags.melee,id)
        probe(id,index,base,"already")
        count=count+1
    end
end
assert(count==28 and entry.instance.count==0 and not entry.instance.hook)
probe("BoneshatterPlayer",1,"Oak Greathammer","already")
probe("ChargedSlashPlayer",3,"Greatsword")
probe("ChannelledBloodiedBladePlayer",2,"Greatsword","already")
probe("CyclonePlayer",2,"Greatsword","already")
probe("CyclonePlayer",3,"Greatsword","already")
local id="EvisceratePlayer"
local manual="Eviscerate deals 38% increased Damage\nEviscerate deals 40% increased Damage against Heavy Stunned enemies"
local baseline,melee=fixture(id,1,"Greatsword",manual)
assert(melee~=0)
toggle(false)
assert(equal(baseline,build.calcsTab.mainOutput.TotalDPS))
toggle(true)
assert(not entry.instance.targets[id])
local function notice()
    for _,line in ipairs(build.controls.warnings.lines) do
        if line:find("剔骨",1,true) and line:find("自定义词缀",1,true) then return true end
    end
end
local current=entry.spec.version=="1.3.0" or entry.instance.retiredParts
if current then
    assert(entry.instance.retiredParts==28 and notice())
    local menu=manager:show()
    assert(menu.controls.summary2.label():find("自动停用",1,true))
    main:ClosePopup()
    toggle(false)
    assert(not modLib.zhMeleeWarning and not notice())
    toggle(true)
    assert(notice() and equal(baseline,build.calcsTab.mainOutput.TotalDPS))
end
local tab=build.configTab
tab.configSets[tab.activeConfigSetId].customModsList[1].enabled=false
tab:BuildModList()
build.buildFlag=true
frame()
assert(build.calcsTab.mainOutput.TotalDPS<baseline)
if current then assert(not notice()) end
assert(bit.band(build.calcsTab.mainEnv.player.mainSkill.skillCfg.flags,ModFlag.Melee)~=0)
-- With all reviewed parts handled upstream, even switching the plugin
-- must not replace createActiveSkill or mutate the shared skill tables.
local set=data.skills[id].statSets[1]
local before=fixture(id,1,"Greatsword","20% increased Melee Damage")
local calcs=require("Modules.CalcBase")
local original=calcs.createActiveSkill
assert(set.baseFlags.melee and not rules.missing(original,data.skills[id],rules.list[1],1))
local unit=LoadModule("Adapter/CalcFixes/Main")
unit.manager={engine="0.29.0"}
assert(not unit:verified())
toggle(false)
assert(set.baseFlags.melee and calcs.createActiveSkill==original and equal(build.calcsTab.mainOutput.TotalDPS,before))
toggle(true)
assert(calcs.createActiveSkill==original and equal(build.calcsTab.mainOutput.TotalDPS,before))
local prior=calcs.createActiveSkill
manager:start()
assert(prior==calcs.createActiveSkill and equal(build.calcsTab.mainOutput.TotalDPS,before))
assert(manager:open("calc-fixes"))
frame()
assert(main.popups[1].controls.status.label:find("原版",1,true))
if current then
    assert(main.popups[1].controls.status.label:find("自动停用",1,true))
    assert(main.popups[1].controls.info.label:find("法师之血",1,true))
end
main:ClosePopup()
return count
end
