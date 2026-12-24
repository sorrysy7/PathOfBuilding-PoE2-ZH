-- Exercise the real 1_0 renderer, hit testing, translated search and tooltips.
-- All positions come from the pinned tree. No images or character files needed.
return function(load, output)
    load([=[<PathOfBuilding2>
        <Build targetVersion="0_1" className="Duelist" ascendClassName="Master at Arms"
            level="60" characterLevelAutoMode="false" mainSocketGroup="1" viewMode="TREE"/>
        <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
            <Gem nameSpec="Fireball" skillId="FireballPlayer" enabled="true" level="12" quality="10"/>
        </Skill></SkillSet></Skills>
    </PathOfBuilding2>]=])
    local tree, spec, view = modLib.zhTree, build.spec, build.treeTab.viewer
    assert(tree and tree.enabled and ZhCN.active and spec.treeVersion == "1_0")
    local vp = { x=0, y=0, width=1440, height=960 }
    local function draw(node, events)
        local query = view.searchStr
        view:Focus(node, vp, build)
        view.searchStr = query -- 0.28 Focus also sets the search box to the node ID
        view:Draw(build, vp, events or {})
    end
    local function has(text)
        for _,line in ipairs(view.tooltip.lines) do
            if line.text and line.text:find(text, 1, true) then return true end
        end
        return false
    end

    local calcs = build.calcsTab
    local oldCursor, oldShow, oldCalc = GetCursorPos, tree.showHidden, rawget(calcs, "GetMiscCalculator")
    local count = 0
    local ok, err = pcall(function()
        GetCursorPos = function() return vp.width/2, vp.height/2 end
        calcs.GetMiscCalculator = function() error("Locked node requested a stat comparison") end
        tree.showHidden = true
        local hub = assert(spec.nodes[48549])
        view.searchStr = ZhCN.translate(hub.dn)
        draw(hub)
        assert(view.hoverNode == hub and view.searchStrResults[hub.id])
        assert(has(view.searchStr) and has("20%") and has("未解锁"))
        for _,id in ipairs({24344, 29530, 53835}) do
            assert(has(ZhCN.translate(spec.nodes[id].dn)), "Missing prerequisite "..id)
        end
        local before = build.buildFlag
        for _,key in ipairs({"LEFTBUTTON", "RIGHTBUTTON"}) do
            draw(hub, {{type="KeyDown", key=key}, {type="KeyUp", key=key}})
            assert(not hub.alloc and not spec.allocNodes[hub.id] and build.buildFlag == before)
        end
        -- Keep the exact same query when hiding and revealing the cluster.
        tree.showHidden = false
        draw(hub)
        assert(not view.hoverNode and not view.searchStrResults[hub.id])
        tree.showHidden = true
        draw(hub)
        assert(view.hoverNode == hub and view.searchStrResults[hub.id])

        -- A single Warband slot represents three mutually exclusive passives.
        local slot = spec.nodes[2714]
        view.searchStr = ZhCN.translate(spec.nodes[26959].dn)
        draw(slot)
        assert(view.hoverNode == slot and view.searchStrResults[slot.id] and has("未解锁"))
        for _,id in ipairs({15479, 26959, 5252}) do
            assert(not view.searchStrResults[id] and has(ZhCN.translate(spec.nodes[id].dn)))
        end
        view.searchStr = ""
        for id,node in pairs(spec.nodes) do
            if node.unlockConstraint and node.type ~= "OnlyImage" then
                assert(tree.lock(spec, node) and not tree.reportable(build, node), "Unexpected unlocked node "..id)
                draw(node)
                assert(view.hoverNode == node and has("未解锁"), "Missing locked tooltip "..id)
                count = count + 1
            end
        end
        assert(count == 192, "Review changed hidden node count: "..count)
    end)
    GetCursorPos, tree.showHidden, calcs.GetMiscCalculator = oldCursor, oldShow, oldCalc
    assert(ok, err)
    output("HIDDEN", count, "locked nodes, prerequisites, Warband choices, search and click guards")
end
