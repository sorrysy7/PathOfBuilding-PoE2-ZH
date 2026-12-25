-- Use disposable native controls. Rejected batches must leave no partial
-- inventory additions and pasted items must not be worn by the Knight.
return function(load,output)
local PasteGear=LoadModule("Adapter/CalcFixes/SquirePaste")
local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local raws=LoadModule("Adapter/CalcFixes/SquireExample")
load([[<PathOfBuilding2>
<Build targetVersion="0_1" className="Duelist" level="93" mainSocketGroup="1" characterLevelAutoMode="false"/>
<Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
<Gem nameSpec="Summon Squire" skillId="SquireCompanionPlayer" enabled="true" level="20" quality="0"/>
<Gem nameSpec="Whirling Assault" skillId="WhirlingAssaultPlayer" enabled="true" level="19" quality="0"/>
<Gem nameSpec="Tempest Bell" skillId="TempestBellPlayer" enabled="true" level="19" quality="0"/>
</Skill></SkillSet></Skills>
</PathOfBuilding2>]])
local manager=main.pluginManager
local tab=build.itemsTab
local n=#tab.itemOrderList
local weapon=tab.slots["Weapon 1"].selItemId
local plan=Plan.empty()
local staff=raws["Weapon 1"]
for _,bad in ipairs({"", "https://example.invalid",staff.."\n"..staff,staff.."\nRarity: Rare\nBroken",
        staff.."\nRarity: UNIQUE\nMageblood\nHeavy Belt\nImplicits: 0",
        staff.."\n"..string.rep("x",33000),staff.."\0"}) do
    assert(not PasteGear.add(plan,tab,bad))
    assert(#tab.itemOrderList==n and not next((Plan.items(plan,tab))))
end
assert(manager:open("squire-dps"))
local panel=manager.byId["squire-dps"].instance
local function c() return panel.popup.controls end
assert(not panel.result and not next(panel.items))
c().reset:Click()
local before=panel.result.total
local text=staff
local paste=Paste
Paste=function() return text end
c().pasteGear:Click()
assert(panel.result and not panel.items.Helmet and panel.plan.refs.Helmet==0 and panel.plan.refs["Weapon 1"]>0)
assert(tab.slots["Weapon 1"].selItemId==weapon and #tab.itemOrderList==n+1)
text=table.concat({staff,raws.Helmet,raws["Body Armour"],raws.Gloves,raws.Boots},"\n\n"):gsub("\n","\r\n")
c().pasteGear:Click()
c().pasteGear:Click()
Paste=paste
assert(panel.plan.gearSource=="paste" and not panel.missing and not panel.items["Weapon 2"])
assert(#tab.itemOrderList==n+5 and tab.slots["Weapon 1"].selItemId==weapon)
assert(math.abs(panel.result.total-before)<0.01)
assert(not Plan.load(build))
c().apply:Click()
c().close:Click()
runCallback("OnFrame")
assert(not launch.promptMsg,launch.promptMsg)
local function verify()
    local saved=Plan.load(build)
    local out=build.calcsTab.mainOutput
    assert(saved.gearSource=="paste" and saved.x.syncCombat and not out.SquireExample)
    assert(math.abs(out.SquireDPS-before)<0.01)
end
verify()
load(build:SaveDB("code"))
verify()
output("SQUIRE_PASTE","real controls, one item, batch, duplicates, invalid input, no Knight auto-equip, save/reload")
end
