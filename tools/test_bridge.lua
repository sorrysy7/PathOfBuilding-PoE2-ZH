-- A synthetic Duelist reaches the three sisters only from the cold branch.
-- The other two notables are connected through the unlocked centre; they
-- cannot reach the start by going around the outside of the cluster.
return function(load, output)
    local centre, cold, fire, lightning = 48549, 53835, 29530, 24344
    local function fixture(common, one, two, active)
        local function nodes(list) return table.concat(list, ",") end
        local all = {}
        for _, list in ipairs({common, one, two}) do
            for _, id in ipairs(list) do all[#all + 1] = id end
        end
        load(([=[<PathOfBuilding2>
  <Build targetVersion="0_1" className="Duelist" ascendClassName="Master at Arms" level="90" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
  <Tree activeSpec="1">
    <Spec classId="3" classInternalId="3" ascendClassId="1" ascendancyInternalId="Duelist1" treeVersion="1_0" nodes="%s" masteryEffects="">
      <WeaponSet1 nodes="%s"/><WeaponSet2 nodes="%s"/>
    </Spec>
  </Tree>
  <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
    <Gem skillId="EvisceratePlayer" enabled="true" level="12" quality="0"/>
  </Skill></SkillSet></Skills>
  <Items activeItemSet="1" weaponSet="%d"><Item id="1">
Rarity: NORMAL
Greatsword
Item Level: 80
Implicits: 0
</Item><ItemSet id="1" weaponSet="%d"><Slot name="Weapon 1" itemId="1"/><Slot name="Weapon 1 Swap" itemId="1"/></ItemSet></Items>
</PathOfBuilding2>]=]):format(nodes(all), nodes(one), nodes(two), active, active))
        assert(build.spec.curClassName == "Duelist" and build.calcsTab.mainEnv.weaponSet == active, "Wrong fixture class or active weapon set")
    end
    local function effects(expected)
        local db = build.calcsTab.mainEnv.modDB
        for _, stat in ipairs({"ColdExposureEffect", "EnemyShockMagnitude"}) do
            assert(db:Sum("INC", nil, stat) == expected, "Incorrect hidden notable contribution to " .. stat)
        end
    end
    local function frame()
        build.buildFlag = true
        runCallback("OnFrame")
        assert(not launch.promptMsg, "Tree failed to recalculate")
    end
    local all = {cold, centre, fire, lightning}
    local function bridge()
        for _, id in ipairs(all) do
            local n = assert(build.spec.allocNodes[id], "Dropped a connected passive " .. id)
            assert(n.alloc and n.connectedToStart and n.allocMode == 2, "Incorrect bridge topology " .. id)
        end
        effects(20)
    end

    fixture({}, {}, {}, 2)
    local common = {}
    local route = assert(build.spec:GetAllocationPath(build.spec.nodes[23209], 0), "No path from Duelist")
    for i = #route, 1, -1 do
        local n = route[i]
        assert(not n.unlockConstraint and not n.ascendancyName, "Unexpected gated access path")
        common[#common + 1] = n.id
    end
    assert(common[#common] == 23209)
    fixture(common, {}, {cold}, 2)
    effects(0)
    -- A legacy export has already lost the other three nodes. Restoration
    -- must be deliberate, one undo step, and scoped to the surviving set.
    local planner=assert(modLib.zhTree)
    local extra,m=planner.plan(build.spec)
    assert(m==2 and #extra==3)
    build.treeTab.controls.zhTreeCompare:Click()
    local panel=assert(main.popups[1]).controls
    assert(panel.ehp2.height==16 and panel.ehp2.label:find("%d"))
    panel.restore:Click()
    frame()
    bridge()
    assert(not planner.plan(build.spec))
    build.spec:Undo()
    frame()
    assert(build.spec.nodes[cold].alloc and not build.spec.nodes[centre].alloc)
    effects(0)
    fixture(common, {}, {cold, centre}, 2)
    effects(0) -- A reachable but locked centre must not grant modifiers.
    -- Both branches have independent legal paths. Together they still must
    -- not satisfy a same-set requirement.
    fixture(common, {}, {}, 2)
    local one, two = {}, {cold, centre}
    for _, id in ipairs({lightning, fire}) do
        local list = id == lightning and one or two
        for _, n in ipairs(assert(build.spec:GetAllocationPath(build.spec.nodes[id], 0))) do
            assert(n.id ~= centre)
            list[#list + 1] = n.id
        end
    end
    fixture(common, one, two, 2)
    assert(build.spec.allocNodes[lightning].allocMode == 1 and build.spec.allocNodes[fire].allocMode == 2)
    effects(0)
    fixture(common, {}, all, 1)
    effects(0)
    fixture(common, {}, all, 2)
    bridge()
    load(assert(build:SaveDB("bridge")))
    bridge()
    local spec = build.spec
    spec:ResetUndo()
    spec:DeallocNode(spec.nodes[lightning])
    spec:AddUndoState()
    frame()
    assert(spec.allocNodes[cold] and not spec.allocNodes[centre] and not spec.allocNodes[lightning] and not spec.allocNodes[fire], "Incorrect refund through a hidden hub")
    effects(0)
    spec:Undo()
    frame()
    bridge()
    -- Native hidden effects are independent of the optional combat condition.
    -- The extra elemental damage comes from the three surrounding nodes.
    if main.zhGains and main.zhGains.enabled then
        local control = assert(build.configTab.varControls[main.zhGains.option])
        local function charged(on)
            control.state = on
            control.changeFunc(on)
            frame()
            local skill = build.calcsTab.mainEnv.player.mainSkill
            for _, element in ipairs({"Cold", "Fire", "Lightning"}) do
                assert(skill.skillModList:Sum("BASE", skill.skillCfg, "DamageGainAs" .. element) == (on and 15 or 0), "Unexpected " .. element .. " gain")
            end
            effects(20)
            return build.calcsTab.mainOutput.TotalDPS
        end
        local base = charged(false)
        assert(charged(true) > base and charged(false) == base, "Charge condition failed to roundtrip")
    end
    fixture({34463,50042}, {}, {}, 2)
    local spec=build.spec
    assert(spec.allocNodes[50042])
    local function paid()
        local _,_,_,_,a,b,c=spec:CountAllocNodes()
        assert(a==0 and b==0 and c==0, "Free weapon mastery charged to set")
    end
    for m,id in ipairs({46444,32805,49122}) do
        spec.allocMode=m
        spec:AllocNode(spec.nodes[id])
        assert(spec.nodes[id].alloc and spec.nodes[id].allocMode==m)
    end
    paid()
    spec.allocMode=2
    spec:AllocNode(spec.nodes[13437])
    assert(spec.allocNodes[46444] and spec.allocNodes[13437] and spec.allocNodes[49122] and not spec.allocNodes[32805])
    paid()
    local reward=assert(spec.nodes[46213])
    assert(reward.isQuestReward)
    spec:AllocNode(reward)
    assert(reward.alloc and reward.allocMode==0)
    paid()
    -- Even if a legacy export associates a quest reward with one weapon,
    -- the bonus is shared no matter which set is currently selected.
    fixture({}, {}, {46213}, 1)
    assert(build.spec.allocNodes[46213] and build.spec.allocNodes[46213].allocMode==0)
    output("BRIDGE", #common, "Duelist, hidden hub, weapon-set isolation, native effects, XML roundtrip and undo")
end
