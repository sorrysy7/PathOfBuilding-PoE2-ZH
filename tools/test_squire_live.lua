-- The same loadout must be evaluated in the real sidebar, temporary tree
-- and weapon-set passes, and after native XML reload. No profile data needed.
return function(load,output,switch)
local function gem(id)
    local skill=data.skills[id]
    local gem=assert(data.gems[data.gemForSkill[skill]])
    return ('<Gem nameSpec="%s" skillId="%s" gemId="%s" variantId="%s" enabled="true" level="20" quality="0"/>')
        :format(skill.name,id,gem.gameId,gem.variantId)
end
local function fixture(extra)
    load(([=[<PathOfBuilding2>
    <Build targetVersion="0_1" className="Duelist" level="92" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
    <Skills activeSkillSet="1"><SkillSet id="1">
    <Skill enabled="true" mainActiveSkill="1">%s</Skill>
    <Skill enabled="true" mainActiveSkill="1">%s</Skill></SkillSet></Skills>
    </PathOfBuilding2>]=]):format(gem("SquireCompanionPlayer")..extra,gem("FireballPlayer")))
end
local m=main.pluginManager
local e=m.byId["squire-dps"]
local function frame()
    runCallback("OnFrame")
    assert(not launch.promptMsg,launch.promptMsg)
    assert(not e.failed,e.lastError)
    return build.calcsTab.mainOutput
end
local function recalc()
    build.buildFlag=true
    return frame()
end
local function open()
    assert(m:open("squire-dps"),e.lastError)
    return e.instance
end
local function controls() return e.instance.popup.controls end
local function apply()
    assert(controls().apply:IsEnabled())
    controls().apply:Click()
    controls().close:Click()
    assert(build.buildFlag)
    return frame()
end
local function eq(x,y)
    assert(x and y and math.abs(x-y)<1e-6*math.max(1,math.abs(y)),tostring(x).." expected "..tostring(y))
end
local function sidebar(text)
    for _,row in ipairs(build.controls.statBox.list) do
        if row[1] and StripEscapes(row[1]):find(text,1,true) then return true end
    end
end
fixture(gem("WhirlingAssaultPlayer")..gem("TempestBellPlayer"))
local initial=build.calcsTab.mainOutput
assert(initial.SquireActive and not initial.SquireDPS and initial.SquireNote:find("F6") and sidebar("F6"))
assert(not build:SaveDB("unchanged"):find("<SquirePlan"))
local p=open()
if controls().pasteGear then
    assert(not p.result and not next(p.items))
    controls().reset:Click()
end
local start=p.result.total
assert(p.plan.source=="owner" and p.plan.x.near and p.plan.x.life==initial.Life)
local out=apply()
eq(out.SquireDPS,start)
eq(start,out.SquireWhirlDPS+out.SquireImpactDPS+out.SquireWaveDPS)
assert(out.SquireExample and out.CombinedDPS==initial.CombinedDPS and out.FullDPS==initial.FullDPS)
assert(sidebar(ZhCN.active and "侍从秒伤" or "Squire DPS") and sidebar("F6"))
local calc,base=build.calcsTab:GetMiscCalculator()
eq(base.SquireDPS,start)
local node=assert(build.spec.nodes[54036]) -- Minions deal 10% increased Damage
local plus=calc({addNodes={[node]=true}},false)
assert(plus.SquireDPS>start and plus.CombinedDPS==base.CombinedDPS)
local tip={rows={},AddLine=function(self,_,s) table.insert(self.rows,s) end}
assert(build:AddStatComparesToTooltip(tip,base,plus,"Test",1)>0)
local lines=table.concat(tip.rows," ")
assert(lines:find(ZhCN.active and "侍从秒伤" or "Squire DPS") and lines:find("+",1,true))
local tab=build.calcsTab
eq(tab:CalculateCombinedOffDefStat(plus,base),plus.SquireDPS/start-1)
eq(tab:CalculatePowerStat({stat="CombinedDPS"},plus,base),plus.SquireDPS-start)
eq(tab:CalculatePowerStat({stat="TotalDPS"},plus,base),plus.SquireDPS-start)
local planner=m.byId["tree-planner"].instance
if planner then eq(planner.compare(build)[1].dps,start) end
node.alloc,node.allocMode=true,0
build.spec.allocNodes[node.id]=node
eq(recalc().SquireDPS,plus.SquireDPS)
local again=open()
eq(again.result.total,plus.SquireDPS)
controls().slot3:SetSel(1)
assert(again.result.total<plus.SquireDPS)
controls().close:Click()
eq(frame().SquireDPS,plus.SquireDPS)
again=open()
eq(again.result.total,plus.SquireDPS)
controls().slot3:SetSel(1)
local lower=again.result.total
eq(apply().SquireDPS,lower)
open()
controls().page3:Click()
controls().inc:SetText(tostring(again.plan.x.inc+9),true)
local manual=again.result.total
eq(apply().SquireDPS,manual)
node.alloc=nil
build.spec.allocNodes[node.id]=nil
local changed=recalc().SquireDPS
assert(changed<manual)
eq(open().result.total,changed)
controls().copy1:Click()
local staff=again.plan.refs["Weapon 1"]
assert(staff>0)
eq(apply().SquireDPS,changed)
local saved=build:SaveDB("live")
assert(saved:find("adjustinc="))
load(saved)
eq(build.calcsTab.mainOutput.SquireDPS,changed)
local group=build.skillsTab.socketGroupList[1]
for _,n in ipairs({2,3,1}) do
    group.mainActiveSkill=n
    eq(recalc().SquireDPS,changed)
    assert(not sidebar("Skill disabled"))
end
build.mainSocketGroup=2
assert(not recalc().SquireActive and not sidebar("F6"))
build.mainSocketGroup=1
eq(recalc().SquireDPS,changed)
switch(false,"squire-dps")
assert(not frame().SquireActive and build:SaveDB("off"):find("<SquirePlan"))
switch(false)
switch(true,"squire-dps")
eq(frame().SquireDPS,changed)
switch(true)
eq(frame().SquireDPS,changed)
open()
controls().page2:Click()
controls().uptime:SetText("0",true)
assert(apply().SquireDPS==0 and sidebar(ZhCN.active and "侍从秒伤" or "Squire DPS"))
build.itemsTab:DeleteItem(build.itemsTab.items[staff])
local missing=recalc()
assert(not missing.SquireDPS and missing.SquireNote:find("F6"))
fixture("")
local empty=open()
assert(not empty.result and not controls().apply:IsEnabled())
if controls().pasteGear then
    controls().reset:Click()
    controls().page2:Click()
end
controls().whirlLv:SetText("21",true)
local solo=empty.result.total
eq(apply().SquireDPS,solo)
load(build:SaveDB("manual"))
eq(build.calcsTab.mainOutput.SquireDPS,solo)
assert(build.calcsTab.mainOutput.SquireWaveDPS==0)
-- Some exports identify the granted gem by name only. FindSkillGem
-- excludes ascendancy skills, leaving an unrelated Whirling Assault.
-- Do not invent a grant before the node actually exists.
local named=[=[<PathOfBuilding2>
<Build targetVersion="0_1" className="Duelist" level="97" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
<Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="nil">
<Gem nameSpec="Summon Squire" enabled="true" level="20" quality="0"/>
<Gem nameSpec="Whirling Assault" enabled="true" level="21" quality="0"/>
<Gem nameSpec="Tempest Bell" enabled="true" level="21" quality="20"/>
</Skill></SkillSet></Skills></PathOfBuilding2>]=]
load(named)
assert(not build.calcsTab.mainOutput.SquireActive)
local mentor=build.spec.nodes[52006]
mentor.alloc,mentor.allocMode=true,0
build.spec.allocNodes[52006]=mentor
assert(recalc().SquireActive)
local owner=LoadModule("Adapter/CalcFixes/SquireOwner").read(build)
assert(owner.selected and owner.squireLv==20 and owner.whirlLv==21 and owner.bellLv==21)
local grants=0
for _,g in ipairs(build.skillsTab.socketGroupList) do
    if g.source=="Tree:52006" then grants=grants+1 assert(#g.gemList==3) end
end
assert(grants==1)
output("SQUIRE_LIVE",start,plus.SquireDPS,lower,"sidebar, tooltips, power, tree, gear, XML, toggle, zero, missing")
end
