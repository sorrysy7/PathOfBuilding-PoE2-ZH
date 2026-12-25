-- A user-level regression for the bridge between Gem, F6 and all live
-- calculations. Synthetic items only. No networking or account required.
return function(load,output)
local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local Owner=LoadModule("Adapter/CalcFixes/SquireOwner")
local Live=LoadModule("Adapter/CalcFixes/SquireLive")
local PasteGear=LoadModule("Adapter/CalcFixes/SquirePaste")
local manager=main.pluginManager
local function gem(id,off)
    local e=assert(data.skills[id])
    local g=assert(data.gems[data.gemForSkill[e]])
    return ('<Gem nameSpec="%s" skillId="%s" gemId="%s" variantId="%s" enabled="%s" level="%d" quality="0"/>')
        :format(e.name,id,g.gameId,g.variantId,off and "false" or "true",e.support and 1 or 20)
end
local function gear(name)
    return "Rarity: NORMAL\n"..name.."\nImplicits: 0"
end
local function frame()
    runCallback("OnFrame")
    assert(not launch.promptMsg,launch.promptMsg)
    local plugin=manager.byId["squire-dps"]
    assert(not plugin.failed,plugin.lastError)
    return build.calcsTab.mainOutput
end
local function eq(x,y)
    assert(x and y and math.abs(x-y)<1e-6*math.max(1,math.abs(y)),tostring(x).." vs "..tostring(y))
end
local function setup(gems,raw)
    load(([=[<PathOfBuilding2>
    <Build targetVersion="0_1" className="Duelist" level="95" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
    <Skills activeSkillSet="1"><SkillSet id="1">
    <Skill enabled="true" mainActiveSkill="1">%s%s</Skill></SkillSet></Skills>
    </PathOfBuilding2>]=]):format(gem("SquireCompanionPlayer"),gems))
    local p=Plan.empty()
    Live.bind(p,Owner.read(build),true)
    assert(PasteGear.add(p,build.itemsTab,raw))
    Plan.save(build,p)
    return frame(),p,Plan.items(p,build.itemsTab)
end
local function panel()
    assert(manager:open("squire-dps"))
    return manager.byId["squire-dps"].instance
end
local maces=gear("Akoyan Club").."\n"..gear("Morning Star")
local speed=gem("SupportRapidAttacksPlayerTwo")
local sockets=gem("SunderPlayer")..gem("MoltenForgeFallPlayer")..speed..gem("SupportStoicismPlayerTwo")
local out,p,items=setup(sockets,maces)
assert(out.SquireSkillId=="SunderPlayer" and not out.SquireExample and not out.SquireRotation)
eq(out.SquireDPS,out.SquireHitDPS+out.SquireDotDPS)
local a=assert(Plan.evaluate(p,items))
assert(a.used==1 and a.hits==2 and #a.supports==1 and a.supports[1]=="SupportRapidAttacksPlayerTwo")
eq(a.total,out.SquireDPS)
eq(a.burst*a.speed,a.hitDPS)
local old=a.total
local ui=panel()
local function c() return ui.popup.controls end
assert(c().action and c().part)
c().part:SetSel(2)
assert(ui.result.part==2 and ui.result.total~=old)
local wave=ui.result.total
c().page2:Click()
assert(not c().whirlLv and not c().hits and c().recent)
c().recent:SetSel(2)
assert(ui.result.used==2 and ui.result.total>wave)
c().uptime:SetText("50",true)
local applied=ui.result.total
c().page4:Click()
assert(c().detail1)
c().apply:Click()
c().close:Click()
eq(frame().SquireDPS,applied)
local bytes=build:SaveDB("code")
load(bytes)
eq(frame().SquireDPS,applied)
local plan=assert(Plan.load(build))
assert(plan.action=="SunderPlayer" and plan.part==2 and plan.extraActions==1)
ui=panel()
assert(c().part.selIndex==2)
c().action:SetSel(3)
assert(ui.result.id=="MoltenForgeFallPlayer" and ui.result.time>=6 and ui.result.used==1)
local forge=ui.result.total
c().apply:Click()
c().close:Click()
eq(frame().SquireDPS,forge)
local calc,base=build.calcsTab:GetMiscCalculator()
eq(base.SquireDPS,forge)
eq(calc({},false).SquireDPS,forge)
local group=build.skillsTab.socketGroupList[build.mainSocketGroup]
group.gemList[3].enabled=false
build.buildFlag=true
local stale=frame()
assert(stale.SquireActive and not stale.SquireDPS and stale.SquireNote)
ui=panel()
assert(not ui.result)
c().action:SetSel(1)
assert(ui.result.id=="SunderPlayer" and ui.result.part==1)
c().close:Click()
local dag,dp,di=setup(gem("ShadowAssaultPlayer")..speed,gear("Bloodletting Dagger"))
local dr=assert(Plan.evaluate(dp,di))
assert(dag.SquireSkillId=="ShadowAssaultPlayer" and dr.total>0 and not dr.rotation)
eq(dr.total,dag.SquireDPS)
local unsupported=setup(gem("ShadowAssaultPlayer"),maces)
assert(unsupported.SquireActive and unsupported.SquireNote and not unsupported.SquireDPS)
local slow=setup(gem("SunderPlayer")..gem("SupportRapidAttacksPlayerTwo",true),maces)
assert(slow.SquireDPS>0 and slow.SquireDPS<old)
local rolling,rp,ri=setup(gem("RollingSlamPlayer"),gear("Aberrant Sledge"))
local rr=assert(Plan.evaluate(rp,ri))
assert(rolling.SquireDPS>0 and rr.part>1)
rp.action,rp.part="RollingSlamPlayer",1
assert(not Plan.evaluate(rp,ri),"explicit zero-damage part changed silently")
local bell=setup(gem("TempestBellPlayer"),gear("Aegis Quarterstaff"))
assert(bell.SquireNote and not bell.SquireDPS)
output("SQUIRE_ACTIONS","dual maces, dagger, cooldown, part selection, inactive gems, invalid weapon, zero part, XML and live previews")
end
