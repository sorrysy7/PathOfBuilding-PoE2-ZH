-- Optional, local-only regression. Use the three scrubbed snapshots in order:
-- python3 -B tools/test_candidate.py --app <app> [--plugin-package <json>]
--     --squire-profiles <dual-maces.xml> <pillar.xml> <duality.xml>
-- A headless harness may pass one XML string instead (fourth argument).
-- Never write a build or log account, character, file or item identifiers.
return function(load,output,switch,xml,profile,open,read,paths)
local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local Advisor=LoadModule("Adapter/GearAdvisor/Engine")
local Preview=LoadModule("Adapter/GearAdvisor/Preview")
local manager=main.pluginManager
local cases={
    -- Sunder starts at 20, then +1 from corruption, +1 slam and +2 melee.
    {weapon="Brutus' Lead Sprinkler",skill="SunderPlayer",level=24,owner=742,str=1434,slot=2,after=1411},
    {weapon="Pillar of the Caged God",skill="WhirlingAssaultPlayer",level=21,owner=723,str=1133,slot=5,after=1133},
    {weapon="Duality",skill="WhirlingAssaultPlayer",level=19,owner=483,str=828,slot=4,after=692},
}
local function eq(actual,expected,where)
    assert(type(actual)=="number" and math.abs(actual-expected)<=1e-7*math.max(1,expected),
        where.." got "..tostring(actual)..", expected "..tostring(expected))
end
local function frame()
    runCallback("OnFrame")
    assert(not launch.promptMsg,launch.promptMsg)
    return build.calcsTab.mainOutput
end
local function verify(out,c,str,dps,where)
    assert(out.SquireActive and not out.SquireExample and out.SquireSkillId==c.skill,where.." wrong actor or skill")
    assert(out.SquireDPS and out.SquireDPS>0 and out.SquireDPS<math.huge,where.." missing DPS")
    eq(out.SquireStr,str,where.." STR")
    eq(out.SquireDPS,dps,where.." DPS")
    eq(Advisor.damage(out),dps,where.." advisor")
end
local function panel(str,dps)
    assert(manager:open("squire-dps"))
    local ui=manager.byId["squire-dps"].instance
    local result=assert(ui.result,"No F6 result")
    eq(result.total,dps,"F6 DPS")
    eq(result.str,str,"F6 STR")
    return ui
end
local function exercise(bytes,index)
    load(bytes)
    local plan=assert(Plan.load(build),"Missing applied loadout")
    local items,missing=Plan.items(plan,build.itemsTab)
    assert(not missing and items["Weapon 1"] and plan.source=="owner")
    local title=items["Weapon 1"].title
    if not index then
        for i,c in ipairs(cases) do if c.weapon==title then index=i break end end
    end
    local c=assert(cases[index],"Unknown test loadout")
    assert(title==c.weapon,"Unexpected Squire profile order")
    for i,slot in ipairs(Plan.slots) do
        if i~=2 or c.slot==2 then assert(plan.refs[slot]>0 and items[slot],"Missing real Squire item")
        else assert(plan.refs[slot]==0 and not items[slot],"Unexpected offhand") end
    end
    local live=frame()
    eq(live.Str,c.owner,"Knight STR")
    local dps=assert(live.SquireDPS,"No sidebar estimate")
    verify(live,c,c.str,dps,"sidebar")
    local saved=assert(build:SaveDB("code"))
    load(saved)
    verify(frame(),c,c.str,dps,"reload")
    local calc,base=build.calcsTab:GetMiscCalculator()
    verify(base,c,c.str,dps,"calculator")
    verify(calc({},false),c,c.str,dps,"calculator trial")
    local simulate,preview=Preview.build(build,{}).calcsTab:GetMiscCalculator()
    verify(preview,c,c.str,dps,"F9")
    -- Every Knight here shares STR and wears a +STR ring. Replacing it in
    -- a scratch build must affect the Squire without changing the live plan.
    local request={repSlotName="Ring 1"}
    local trial=calc(request,false)
    assert(trial.SquireStr<c.str and trial.SquireDPS<dps,"Knight gear did not propagate")
    verify(simulate(request,false),c,trial.SquireStr,trial.SquireDPS,"F9 ring removal")
    verify(frame(),c,c.str,dps,"after trial")
    local ui=panel(c.str,dps)
    eq(ui.result.level,c.level,"F6 effective skill level")
    -- Cycle through every panel on each real loadout. Force a frame so
    -- lazily evaluated label callbacks run on both kinds of result.
    for _,page in ipairs({2,3,4,1}) do
        ui.popup.controls["page"..page]:Click()
        verify(frame(),c,c.str,dps,"F6 page "..page)
        eq(ui.result.total,dps,"F6 page "..page)
    end
    if index==1 then
        local parts=ui.popup.controls.part.list
        assert(#parts==2 and parts[1].label~=parts[2].label,"wave and shockwave must be distinguishable")
        eq(ui.result.hitDPS+ui.result.dotDPS,dps,"Sunder hit and DoT")
        assert(ui.result.dotDPS>0 and ui.result.hits==2)
    else
        eq(ui.result.whirlDPS+ui.result.impactDPS+ui.result.waveDPS,dps,"Assault and Bell")
        assert(ui.result.drop>0 and ui.result.drop<ui.result.time)
    end
    ui.popup.controls["slot"..c.slot]:SetSel(1)
    local changed=assert(ui.result,"Empty slot disabled skill")
    assert(changed.total>0 and changed.total<dps,"Squire gear did not propagate")
    eq(changed.str,c.after,"F6 preview STR")
    verify(build.calcsTab.mainOutput,c,c.str,dps,"before Apply")
    assert(ui.popup.controls.apply:IsEnabled())
    ui.popup.controls.apply:Click()
    ui.popup.controls.close:Click()
    local after=frame()
    eq(after.Str,c.owner,"Squire changed Knight STR")
    eq(after.Life,live.Life,"Squire changed Knight life")
    assert(Plan.load(build).refs[Plan.slots[c.slot]]==0,"Apply kept a stale item reference")
    verify(after,c,c.after,changed.total,"after Apply")
    local _,updated=build.calcsTab:GetMiscCalculator()
    verify(updated,c,c.after,changed.total,"updated calculator")
    panel(c.after,changed.total).popup.controls.close:Click()
    load(saved)
    verify(frame(),c,c.str,dps,"restored")
    -- Columns: sample, attack, STR, baseline DPS, no Knight ring, no Squire item.
    output("SQUIRE_PROFILE",index,c.skill,c.str,dps,trial.SquireDPS,changed.total)
end
if paths then
    for i=1,#cases do exercise(assert(read(paths[i]),"Missing Squire XML"),i) end
else
    assert(xml,"Missing Squire XML")
    exercise(xml)
end
end
