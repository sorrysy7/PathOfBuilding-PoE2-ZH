-- Disposable Squire fixture. Compare real F6, F9 and the native item calculator.
return function(load,output)
local function gem(id)
    local skill=assert(data.skills[id],id)
    local g=assert(data.gems[data.gemForSkill[skill]],id)
    return ('<Gem nameSpec="%s" skillId="%s" gemId="%s" variantId="%s" enabled="true" level="20" quality="0"/>')
        :format(skill.name,id,g.gameId,g.variantId)
end
load(([=[<PathOfBuilding2>
<Build targetVersion="0_1" className="Warrior" level="90" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
<Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">%s</Skill></SkillSet></Skills>
<Items activeItemSet="1">
<Item id="1">
Rarity: RARE
Test
Omen Sceptre
Item Level: 82
Implicits: 0
</Item>
<Item id="2">
Rarity: RARE
Test
Iron Ring
Item Level: 82
Implicits: 0
Minions deal 12%% increased Damage
</Item>
<ItemSet id="1"><Slot name="Weapon 1" itemId="1"/><Slot name="Ring 1" itemId="2"/></ItemSet></Items>
<Config activeConfigSet="1"><ConfigSet id="1" title="Default"><CustomModifierBlock title="Test" enabled="true">
+100 to Spirit
</CustomModifierBlock></ConfigSet></Config>
</PathOfBuilding2>]=]):format(gem("SquireCompanionPlayer")..gem("WhirlingAssaultPlayer")..gem("TempestBellPlayer")))

local Engine=LoadModule("Adapter/GearAdvisor/Engine")
local Preview=LoadModule("Adapter/GearAdvisor/Preview")
local Affixes=LoadModule("Adapter/GearAdvisor/Affixes")
local function equal(a,b) return math.abs(a-b)<1e-7*math.max(1,math.abs(b)) end
local function wait(ready)
    for _=1,3000 do
        runCallback("OnFrame")
        assert(not launch.promptMsg)
        if ready() then return end
    end
    error("Timed out waiting for F9")
end
local function candidate(s,slot,base,mod)
    local item=new("Item"):Item("Rarity: RARE\nAdvisor\n"..base.."\nItem Level: 82\nImplicits: 0\n"..mod)
    local entry={item=item,key=mod,label=item.name}
    return assert(Engine.evaluate(s,entry,slot)[1])
end
local function ring(s,mod) return candidate(s,"Ring 1","Iron Ring",mod) end
local life="+300 to maximum Life"
local pending=Preview.build(build,{})
local incomplete=ring(pending,life)
assert(incomplete.squire and not incomplete.beforeDps and not incomplete.afterDps)
assert(not incomplete.dps and incomplete.ehp>0 and Engine.squireHint(pending.calcsTab.mainOutput):find("F6"))
assert(Engine.damage({SquireActive=true,SquireDPS=0,CombinedDPS=123})==0)
assert(Engine.damage({CombinedDPS=123},{SquireActive=true})==nil)

local manager=main.pluginManager
assert(manager:open("squire-dps"))
local panel=manager.byId["squire-dps"].instance
if panel.popup.controls.pasteGear then panel.popup.controls.reset:Click() end
panel.popup.controls.owner:Click()
panel.popup.controls.page2:Click()
panel.popup.controls.near.changeFunc(true)
local expected=assert(panel.result.total)
panel.popup.controls.apply:Click()
panel.popup.controls.close:Click()
wait(function() return not build.buildFlag and build.calcsTab.mainOutput.SquireDPS end)
local live=build.calcsTab.mainOutput
local ownerDPS,revision=live.CombinedDPS,build.outputRevision
assert(equal(live.SquireDPS,expected) and live.SquireDPS~=ownerDPS)
assert(manager:open("gear-advisor"))
local advisor=manager.byId["gear-advisor"].instance
local report=advisor.overview.report
wait(function() return not report.task end)
assert(not report.error,report.error)
assert(report.squire and not report.skillHint and advisor.overview.dialog.controls.hint)
local hint=advisor.overview.dialog.controls.hint.label
assert(hint:find("F6") and hint:find(ZhCN.active and "示例" or "example"))
local s=report.scratch
assert(s.zhSquireSource==build and equal(s.calcsTab.mainOutput.SquireDPS,expected))
local calc=build.calcsTab:GetMiscCalculator()
local upgrade=ring(s,"Minions deal 72% increased Damage")
local ally=ring(s,"Companions deal 28% increased Damage")
local player=ring(s,"360% increased Damage")
local defence=ring(s,life)
local weapon=candidate(s,"Weapon 1","Omen Sceptre","Allies in your Presence deal 82% increased Damage")
assert(upgrade.dps>ally.dps and ally.dps>0 and player.dps<0 and not upgrade.blocked)
assert(defence.ehp>0 and equal(defence.dps,player.dps))
assert(weapon.dps>0 and not weapon.skillConflict and not weapon.blocked)
for _,row in ipairs({upgrade,ally,player,defence,weapon}) do
    local after=calc({repSlotName=row.slot,repItem=row.item},false)
    assert(row.squire and equal(row.beforeDps,expected) and equal(row.afterDps,after.SquireDPS))
    assert(equal(row.beforeEhp,live.TotalEHP) and equal(row.afterEhp,after.TotalEHP))
end
local slots={}
for _,slot in ipairs(report.slots) do slots[slot.entry.name]=slot end
local r=slots["Ring 1"]
local removed=calc({repSlotName="Ring 1"},false)
assert(r.dps>0 and equal(r.dps,100*(1-removed.SquireDPS/expected)))
assert(r.damageScore<100 and r.topDamage.dps>0)
local first=report:legendary(r,"damage")[1]
assert(first.squire and first.dps>0 and equal(first.beforeDps,expected))
for name,id in pairs({["Ring 1"]="Minion",["Weapon 1"]="NearbyAllies"}) do
    local rare=assert(Affixes.suggest(s,slots[name].entry,"damage"))
    assert(rare.dps>0 and rare.comparison.squire)
    -- The imported Knight already lacks attributes. His pre-existing
    -- deficits must not consume all the damage suffixes for both slots.
    for _,mods in ipairs({rare.prefixes,rare.suffixes}) do
        local found=false
        for _,mod in ipairs(mods) do
            if mod.id:find(id) and mod.dps>0 then found=true end
        end
        assert(found,"No Squire damage mod on "..name)
    end
end

-- Recalculate the next step after an accepted upgrade, never against the
-- live Knight or by summing standalone percentages.
local session=advisor.session
assert(session:paste(upgrade.item.raw)=="pasted")
assert(session:paste(weapon.item.raw)=="pasted")
advisor.overview.dialog.controls.manual:Click()
local function ready() return not session.busy end
wait(ready)
for _,row in ipairs(session.results) do
    if row.slot=="Ring 1" then session:step(row) break end
end
wait(ready)
assert(#session.steps==1 and not session.message and session.failed==0)
assert(equal(session.scratch.calcsTab.mainOutput.SquireDPS,upgrade.afterDps))
local second=assert(session.results[1])
assert(second.slot=="Weapon 1" and equal(second.beforeDps,upgrade.afterDps) and second.dps>0)
advisor.dialog.controls.close:Click()
advisor.overview.dialog.controls.close:Click()
assert(build.outputRevision==revision and build.calcsTab.mainOutput==live and live.CombinedDPS==ownerDPS)
assert(build.itemsTab.slots["Ring 1"].selItemId==2 and build.itemsTab.slots["Weapon 1"].selItemId==1)

-- Reapplying F6 invalidates the cached F9 ranking. A real zero remains a
-- valid skill, but has no finite percentage denominator.
assert(manager:open("squire-dps"))
panel.popup.controls.page2:Click()
panel.popup.controls.uptime:SetText("0",true)
panel.popup.controls.apply:Click()
panel.popup.controls.close:Click()
wait(function() return not build.buildFlag and build.calcsTab.mainOutput.SquireDPS==0 end)
assert(report:changed())
local zero=ring(Preview.build(build,{}),life)
assert(not zero.hard and zero.beforeDps==0 and zero.afterDps==0 and not zero.dps and zero.ehp>0)
output("GEAR","Squire DPS, Knight EHP, gear scores, uniques, rare mods and planner")
end
