-- Exercise the actual plugin callbacks, stock controls and build serializer.
return function(load,output,switch)
local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local D=LoadModule("Adapter/CalcFixes/SquireDamage")
local m=main.pluginManager
local e=m.byId["squire-dps"]
local function approx(a,b)
    assert(math.abs(a-b)<0.0001,tostring(a).." vs "..tostring(b))
end
local function open()
    assert(m:open("squire-dps"),tostring(e.lastError))
    return e.instance
end
local function controls()
    local p=main.popups[1]
    assert(p==e.instance.popup)
    p:Draw({x=0,y=0,width=1600,height=960})
    assert(not e.failed,tostring(e.lastError))
    return p.controls
end
local function checkSlots(t)
    for i=1,6 do assert(t["slot"..i]) end
    assert(not t.slot7 and not t.slot2:IsEnabled())
    for _,k in ipairs({"Ring","Amulet","Belt","Charm","Flask"}) do
        assert(not Plan.accept({type=k,base={}},k))
    end
end
local tab=build.itemsTab
local equipped,heroDPS,heroLife=tab.slots["Weapon 1"].selItemId,build.calcsTab.mainOutput.CombinedDPS,build.calcsTab.mainOutput.Life
local n=#tab.itemOrderList
local initial=build:SaveDB("test")
assert(tab.controls.zhSquire and not initial:find("<SquirePlan"))
runCallback("OnKeyDown","F6")
local p=e.instance
assert(p and main.popups[1]==p.popup and p.popup)
-- Use the guide explicitly. An imported build without real Squire gear
-- must not silently receive these items in the normal F6 workflow.
controls().reset:Click()
local c=controls()
checkSlots(c)
for i=1,6 do
    local dd=c["slot"..i]
    for j,v in ipairs(dd.list) do dd.tooltipFunc(dd.tooltip,"HOVER",j,v) end
end
local r,g=p.result,p.gear
assert(r.str==819 and r.iron==409 and r.steps==69 and r.wl==21 and r.bl==21)
assert(r.inc==1153 and r.speed==56 and r.bonus==250 and r.used==2)
approx(r.crit,74.256)
approx(r.base,647.84)
approx(r.time,(1/1.6+1.5+1/(1.6*1.2))/1.56)
local hit=(647.84*1.86*12.53+(137+161.5+62+200.84+647.84*.58)*1.15)*2.8564*1.4*1.35*1.20
approx(r.whirl,hit*1.76)
approx(r.total,hit*(1.76*6+4.4+1.23*3*1.03)/r.time)
approx(r.total,r.whirlDPS+r.impactDPS+r.waveDPS)
local function scenario(change)
    local x=D.example()
    for k,v in pairs(change) do x[k]=v end
    return D.calc(x,g)
end
local alt=scenario({levels=true})
assert(alt.wl==27 and alt.bl==26)
approx(alt.whirl,hit*2.75)
approx(alt.impact,hit*6.38)
approx(scenario({uptime=50}).total,r.total/2)
approx(scenario({isolated=true}).total,r.total*1.25)
approx(scenario({isolated=true,siege=false}).total,r.total)
approx(scenario({res=100,chaosRes=100,reduction=100}).total,0)
assert(scenario({hits=2,waves=10}).spins==2 and scenario({hits=2,waves=10}).waves==4)
assert(scenario({hits=10,waves=10}).waves==5 and scenario({hits=10,waves=10,spins=6}).waves==10)
assert(scenario({life=6899}).steps==68 and scenario({life=6900}).steps==69)
assert(scenario({link=false,near=false}).base==385)
local solo=scenario({bell=false})
assert(solo.used==1 and solo.waves==0 and solo.drop==0 and solo.whirlDPS==solo.total)
if Plan.empty then
    local gear=copyTable(g,true)
    local x=D.example()
    assert(x.rage==0 and x.syncCombat==false and not r.canGainRage and r.rage==0 and r.finality==0)
    -- A two-second lock overlaps the bell animation. Only unlocked enemy
    -- hits generate Combo. The additional spin still deals normal damage.
    gear.finalityPerCombo=0.5
    local lock=D.calc(x,gear)
    assert(lock.finality==2 and lock.spins==2 and x.spins==1)
    approx(lock.time,2*r.turn+r.drop)
    approx(lock.total,scenario({spins=2}).total)
    approx(lock.crit,r.crit)
    x.spins=4
    approx(D.calc(x,gear).total,scenario({spins=4}).total)
    x.bell=false
    local none=D.calc(x,gear)
    assert(none.spins==1 and none.finality==0)
    approx(none.total,solo.total)
    x.bell,x.spins,x.hits=true,1,2
    assert(D.calc(x,gear).spins==4)
    gear.finalityPerCombo=r.drop/4
    approx(D.calc(x,gear).total,scenario({hits=2}).total)
    x.hits,x.rage=6,30
    gear.finalityPerCombo=0
    approx(D.calc(x,gear).total,r.total)
    gear.rageOnHit=1
    x.rage=0
    approx(D.calc(x,gear).total,r.total)
    x.rage=13
    local raging=D.calc(x,gear)
    assert(raging.canGainRage and raging.rage==13)
    for _,key in ipairs({"total","whirlDPS","impactDPS","waveDPS"}) do
        approx(raging[key],r[key]*1.13)
    end
    gear.rageOnHit=4
    approx(D.calc(x,gear).total,raging.total)
    x.rage=99
    approx(D.calc(x,gear).total,r.total*1.3)
    gear.maxRageBonus=-10
    approx(D.calc(x,gear).total,r.total*1.2)
    x.rage=-1
    approx(D.calc(x,gear).total,r.total)
end
if Plan.empty then
    -- Different effective resistances only apply in sync mode. Random
    -- elemental gains and bell ailments must share the same average scale.
    local x=D.example()
    x.res,x.fireRes,x.coldRes,x.lightRes=50,100,0,50
    approx(D.calc(x,g).total,scenario({res=50}).total)
    x.syncCombat=true
    local split=D.calc(x,g)
    local gear=copyTable(g,true)
    gear.gainPhysAsRandom=30
    x.ailments=2
    local dynamic=D.calc(x,gear)
    x.syncCombat=false
    local flat=D.calc(x,gear)
    approx(dynamic.total-split.total,flat.total-scenario({res=50}).total)
    assert(split.total~=scenario({res=50}).total)
    approx(scenario({res=50,syncCombat=true}).total,scenario({res=50}).total)
    approx(scenario({res=100,syncCombat=true,fireRes=0}).total+
        scenario({res=100,syncCombat=true,coldRes=0}).total+
        scenario({res=100,syncCombat=true,lightRes=0}).total-2*scenario({res=100}).total,r.total)
end
assert(not D.calc(D.example(),{weaponType="Two Hand Mace",aps=1.4}))
assert(D.weaponFits("Quarterstaff") and not D.weaponFits("Staff"))
assert(not D.calc(D.example(),{weaponType="Staff",aps=1.6}))
c.slot4:SetSel(1)
assert(p.result.iron==0 and p.result.total<r.total)
controls().slot4:SetSel(2)
approx(p.result.total,r.total)
controls().slot1:SetSel(1)
assert(not p.result and controls().slot2:IsEnabled())
controls().slot1:SetSel(2)
controls().page2:Click()
c=controls()
for _,k in ipairs({"hits","waves","quality","uptime","spins","weakness","whirlLv","bellLv"}) do assert(c[k].SetText,k) end
c.waves:SetText("10",true)
assert(p.result.waves==5)
c.hits:SetText("2",true)
assert(p.result.spins==2)
c.quality:SetText("999",true)
assert(not c.apply:IsEnabled())
c.quality:SetText("20",true)
c.levels.changeFunc(true)
assert(p.result.wl==27)
c.page3:Click()
controls().life:SetText("6800",true)
assert(p.result.steps==68)
controls().page4:Click()
controls().reset:Click()
approx(p.result.total,r.total)
assert(build:SaveDB("test")==initial and #tab.itemOrderList==n)
controls().copy1:Click()
local id=p.plan.refs["Weapon 1"]
assert(id>0 and tab.items[id] and #tab.itemOrderList==n+1)
assert(tab.slots["Weapon 1"].selItemId==equipped)
approx(p.result.total,r.total)
controls().slot3:SetSel(1)
controls().page3:Click()
controls().speed:SetText("-15.5",true)
assert(p.result.speed==4.5)
local after=p.result.total
assert(after<r.total)
controls().apply:Click()
controls().close:Click()
local saved=build:SaveDB("test")
assert(saved:find("<SquirePlan") and not saved:find("wegame.com"))
assert(heroLife==build.calcsTab.mainOutput.Life and heroDPS==build.calcsTab.mainOutput.CombinedDPS)
switch(false,"squire-dps")
load(saved)
assert(build:SaveDB("test"):find("<SquirePlan") and not build.itemsTab.controls.zhSquire)
switch(true,"squire-dps")
m:tick()
assert(build:SaveDB("test"):find("<SquirePlan"))
p=open()
assert(p.plan.refs["Weapon 1"]==id and p.plan.refs.Helmet==0)
approx(p.result.total,after)
assert(p.plan.x.speed==-15.5)
local prior=build.itemsTab.items[id]
build.itemsTab.items[id]=nil
m:tick()
build.itemsTab.items[id]=prior
local items,missing=Plan.items(p.plan,build.itemsTab)
assert(missing and not items["Weapon 1"])
controls().clear:Click()
assert(not p.result)
controls().close:Click()
load(initial)
assert(not build:SaveDB("test"):find("<SquirePlan"))
p=open()
controls().reset:Click()
approx(p.result.total,r.total)
controls().close:Click()
switch(false,"squire-dps")
assert(not build.itemsTab.controls.zhSquire)
switch(true,"squire-dps")
m:tick()
assert(build.itemsTab.controls.zhSquire)
output("SQUIRE",r.total,alt.total,solo.total)
end
