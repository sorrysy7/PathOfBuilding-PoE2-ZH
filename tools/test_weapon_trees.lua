-- Exercise the upstream Draw click handler, XML round trip and calculators
-- in an isolated Ranger fixture. All three sets use the same Fireball and
-- empty weapon slots, so only the passive allocations can change the result.
return function(load)
    local calcs = require("Modules.CalcBase")
    assert(modLib.zhWeaponTrees, "Weapon-tree plugin must be active")
    load([=[<PathOfBuilding2>
        <Build targetVersion="0_1" className="Ranger" level="60" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
        <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
            <Gem nameSpec="Fireball" skillId="FireballPlayer" enabled="true" level="12" quality="10"/>
        </Skill></SkillSet></Skills>
    </PathOfBuilding2>]=])
    assert(build.itemsTab:GetWeaponSetCount() == 2)
    build.configTab.input.customMods = "Gain an additional Weapon Set"
    build.configTab:BuildModList()
    build.buildFlag = true
    runCallback("OnFrame")
    assert(build.itemsTab:GetWeaponSetCount() == 3)
    local spec = build.spec
    local function click(id, mode)
        local view, node = build.treeTab.viewer, spec.nodes[id]
        spec.allocMode = mode
        local port = {x=0, y=0, width=1160, height=790}
        local scale = port.height / spec.tree.size * view.zoom
        view.zoomX, view.zoomY = -node.x * scale, -node.y * scale
        local old = GetCursorPos
        GetCursorPos = function() return port.width/2, port.height/2 end
        local ok, err = pcall(view.Draw, view, build, port, {
            {type="KeyDown", key="LEFTBUTTON"}, {type="KeyUp", key="LEFTBUTTON"}
        })
        GetCursorPos = old
        assert(ok, err)
        assert(view.hoverNode == node, "Unexpected click target")
    end
    local function result(set)
        local env = calcs.initEnv(build, "CALCULATOR", {weaponSet=set})
        calcs.perform(env)
        assert(env.weaponSet == set)
        return env.player.output, env
    end
    click(56651, 0)
    click(13828, 0)
    local base = result(1)
    click(35234, 1)
    click(49691, 2)
    click(11826, 3)
    -- Clicking a branch from another mode must not delete it or push undo.
    click(35234, 2)
    click(13828, 1)
    assert(spec.nodes[35234].allocMode == 1 and spec.nodes[49691].allocMode == 2)
    assert(spec.nodes[11826].allocMode == 3 and spec.nodes[13828].alloc)
    spec:Undo()
    assert(not spec.nodes[11826].alloc and spec.nodes[35234].alloc and spec.nodes[49691].alloc)
    spec:Redo()
    assert(spec.nodes[11826].allocMode == 3)
    local function verify()
        local first, a = result(1)
        local second, b = result(2)
        local third, c = result(3)
        assert(first.CombinedDPS > base.CombinedDPS and second.CombinedDPS == base.CombinedDPS)
        assert(first.Evasion == base.Evasion and second.Evasion > first.Evasion)
        assert(third.CombinedDPS > first.CombinedDPS and third.Str > first.Str)
        for set,env in ipairs({a,b,c}) do
            for mode,id in ipairs({35234,49691,11826}) do
                assert((env.allocNodes[id] ~= nil) == (mode == set))
            end
            assert(env.allocNodes[56651] and env.allocNodes[13828])
            assert(env.modDB:Sum("BASE", nil, "Multiplier:AllocatedNotable") == (set == 3 and 1 or 0))
        end
        return first.CombinedDPS, second.CombinedDPS, third.CombinedDPS
    end
    local a,b,c = verify()
    local xml = assert(build:SaveDB("weapon-trees"))
    for set=1,3 do assert(xml:find("<WeaponSet"..set, 1, true)) end
    load(xml)
    spec = build.spec
    local aa,bb,cc = verify()
    assert(a == aa and b == bb and c == cc)
    local planner = modLib.zhTree
    local before = assert(build:SaveDB("compare"))
    local rows = planner.compare(build)
    assert(build:SaveDB("compare") == before, "Comparing sets changed the saved build")
    local skill = build.skillsTab.socketGroupList[build.mainSocketGroup]
    local previous = skill.set2
    skill.set2 = false
    local restricted = planner.compare(build)
    skill.set2 = previous
    assert(restricted[2].reason and not restricted[2].dps and restricted[1].dps)
    for set, expected in ipairs({a, b, c}) do
        assert(math.abs(rows[set].dps - expected) < 1e-6 and rows[set].ehp > 0)
        modLib.zhTree:choose(build, set)
        runCallback("OnFrame")
        assert(not launch.promptMsg, launch.promptMsg)
        assert(spec.allocMode == set and build.itemsTab.activeItemSet.weaponSet == set)
        assert(build.calcsTab.mainEnv.weaponSet == set)
        assert(math.abs(build.calcsTab.mainOutput.CombinedDPS - expected) < 1e-6)
    end
    click(35234, 1)
    assert(not spec.nodes[35234].alloc and spec.nodes[49691].alloc and spec.nodes[11826].alloc)
    -- Actual UI clicks on a quest reward grant +30 Spirit to every set.
    -- Another set can also remove it without touching any combat nodes.
    for _,mode in ipairs({3,2}) do
        click(46213,mode)
        local granted=mode==3
        assert(spec.nodes[46213].alloc==granted and spec.nodes[46213].allocMode==0)
        for set=1,3 do
            local value,env=result(set)
            assert((env.allocNodes[46213]~=nil)==granted)
            assert(value.Spirit==base.Spirit+(granted and 30 or 0))
        end
    end
    return a,b,c
end
