-- The 0.28.0 tree already stores weapon-set ownership on each node, including
-- undo/redo and XML. Keep that single source of truth. Never clone or swap the
-- player's allocation map just to calculate a different set.
local W = {}

local function group(n)
    if n == 0 then return ZhCN.active and "公共天赋" or "Shared tree" end
    return (ZhCN.active and "武器组 " or "Weapon set ") .. string.rep("I", n)
end

local function locked(spec, node, mode)
    local tree = modLib.zhTree
    return tree and tree.enabled and (node.unlockConstraint or node.variantRequirement)
        and tree.lock(spec, node, mode) ~= nil
end

-- Keep Shift+RMB notes and socket navigation. In particular, do not let the
-- normal LMB handler silently deallocate a branch owned by another set.
function W.blocked(spec, node, click, trace)
    if click == "RIGHT" and (IsKeyDown("SHIFT") or node.alloc and (node.type == "Socket" or node.containJewelSocket)) then
        return false
    end
    if node.isQuestReward then return false end
    local mode = spec.allocMode or 0
    if not node.alloc and modLib.zhTree.mastery(spec,node) then
        return mode==0 or not spec.allocNodes[50042]
    end
    if node.alloc then return (node.allocMode or 0) ~= mode end
    if mode > 0 and (node.type == "Keystone" or node.type == "Socket" or node.containJewelSocket) then return true end
    -- The stock Shift tracer bypasses GetAllocationPath. Do not let it turn
    -- another set's allocated nodes into nodes of the current set.
    if trace and trace[#trace] == node then
        for _,p in ipairs(trace) do
            if p.alloc and (p.allocMode or 0) ~= mode or locked(spec, p, mode) then return true end
        end
    end
    return locked(spec, node, mode)
end

function W.path(spec, node, trace)
    if node.alloc then return node.depends or {} end
    if not node.path then return {} end
    return spec:GetEffectiveAllocationPath(node, trace and trace[#trace] == node and trace or nil) or {}
end

function W.hint(tooltip, build, node, route)
    if node.isQuestReward then return true end
    local mode = build.spec.allocMode or 0
    local active = build.calcsTab.mainEnv and build.calcsTab.mainEnv.weaponSet
    local owner = node.allocMode or 0
    local mastery=modLib.zhTree.mastery(build.spec,node)
    if mastery and not node.alloc then
        tooltip:AddSeparator(14)
        if not build.spec.allocNodes[50042] or mode==0 then
            tooltip:AddLine(14,"^xF4C57C"..(ZhCN.active and "请先点亮百艺大师，再选择武器组。" or "Allocate Manifold Master and select a weapon set."))
            return false
        end
        tooltip:AddLine(14,"^xF4C57C"..(ZhCN.active and ("免费替换"..group(mode).."的武器精通。") or "Replace this set's free mastery."))
        -- The native add-only preview would double-count the old and new mastery.
        return false
    end
    if node.alloc and owner ~= mode then
        tooltip:AddSeparator(14)
        tooltip:AddLine(14, "^xF4C57C"..(ZhCN.active and ("切换到"..group(owner).."后可修改此点。")
            or ("Switch to "..group(owner).." to edit this passive.")))
    end
    if not node.alloc and mode > 0 and node.path and #node.path > 0 and #route == 0 then
        tooltip:AddSeparator(14)
        tooltip:AddLine(14, "^xF4C57C"..(ZhCN.active and "此组没有可用路径。请先分配公共天赋，或切换武器组。"
            or "No route for this set. Allocate a shared path or change sets."))
        return false
    end
    local scope = node.alloc and owner or mode
    if active and scope > 0 and scope ~= active and (mastery or not node.ascendancyName) then
        tooltip:AddLine(14, "^xF4C57C"..(ZhCN.active and ("主技能按"..group(active).."计算，此点不计入当前结果。")
            or ("The main skill uses "..group(active)..". This passive is inactive.")))
        return false
    end
    return true
end

-- Applied once before the original class is loaded. Every runtime hook is
-- conditional on the plugin, so disabling it restores the stock input rules.
function W.transform(source)
    local function patch(key, replacement)
        local i,j = source:find(key,1,true)
        assert(i and not source:find(key,j+1,true), "WeaponTrees incompatible tree at "..key)
        source = source:sub(1,i-1)..replacement..source:sub(j+1)
    end
    patch('if clickAllocMode and hoverNode and not hoverNode.ascendancyName then',
        'if clickAllocMode and hoverNode and (not hoverNode.ascendancyName or modLib.zhWeaponTrees and modLib.zhTree.mastery(spec,hoverNode)) then')
    patch('string.format("^7Allocating Weapon set %d Mode", allocMode)',
        '(modLib.zhWeaponTrees and ZhCN.active and ("^7正在分配武器组 "..string.rep("I",allocMode).." 的天赋") or string.format("^7Allocating Weapon set %d Mode", allocMode))')
    patch('if treeClick == "LEFT" then', [=[
    if treeClick and hoverNode and spec.treeVersion == "1_0" and modLib.zhWeaponTrees and modLib.zhWeaponTrees.blocked(spec, hoverNode, treeClick, self.tracePath) then
        treeClick = nil
    end
    if treeClick == "LEFT" then]=])
    patch('for _, pathNode in ipairs(hoverNode.path) do',
        'for _, pathNode in ipairs(not hoverNode.alloc and spec.treeVersion == "1_0" and modLib.zhWeaponTrees and modLib.zhWeaponTrees.path(spec, hoverNode) or hoverNode.path) do')
    patch('-- Mod differences', [=[
    local zhWT = build.spec.treeVersion == "1_0" and modLib.zhWeaponTrees
    local zhRoute = zhWT and zhWT.path(build.spec, node, self.tracePath)
    if zhWT and not zhWT.hint(tooltip, build, node, zhRoute) then return end
    -- Mod differences]=])
    patch('local path = (node.alloc and node.depends) or self.tracePath or node.path or { }',
        'local path = zhRoute or (node.alloc and node.depends) or self.tracePath or node.path or { }')
    -- Native alternative routes also have a .root field. It is already
    -- allocated and must not be added to the path a second time.
    patch('for _, node in pairs(path) do', 'for _, node in (zhWT and ipairs or pairs)(path) do')
    patch('node.pathDist .. " points to node"', '(zhRoute and #zhRoute or node.pathDist) .. " points to node"')
    return source
end

-- Native ordinary modifiers already have WeaponSet conditions. Radius jewels,
-- grants and the notable counter are evaluated *before* those conditions, so
-- restrict the environment's private working set at its first merge. Each
-- secondary skill gets its own environment; never filter by the UI selection.
local function filter(env, nodes)
    local set = env.weaponSet
    local removed, armour = 0, 0
    for id, node in pairs(nodes) do
        local owner = node.allocMode or 0
        if owner ~= 0 and owner ~= set or locked(env.spec, node, set) then
            nodes[id] = nil
            if node.type == "Notable" then
                removed = removed + 1
                if node.applyToArmour then armour = armour + 1 end
            end
        end
    end
    env.zhWTNodes, env.zhWTNotables, env.zhWTArmour = nodes, removed, armour
end

function W.install()
    if modLib.zhWeaponTrees then return end
    local calcs = require("Modules.CalcBase")
    require("Modules.CalcSetup")
    local original = assert(calcs.buildModListForNodeList)
    local function hook(env, nodes, finish, first)
        if modLib.zhWeaponTrees == W and first and nodes == env.allocNodes and env.spec
                and env.spec.treeVersion == "1_0" and env.weaponSet and nodes ~= env.spec.allocNodes then
            -- Accelerated passes reuse the node table but reset the DB.
            if env.zhWTNodes ~= nodes then filter(env, nodes) end
            if env.zhWTNotables > 0 then
                env.modDB:NewMod("Multiplier:AllocatedNotable", "BASE", -env.zhWTNotables, "Tree")
            end
            if env.zhWTArmour > 0 then
                env.modDB:NewMod("Multiplier:AllocatedConnectedNotable", "BASE", -env.zhWTArmour, "Tree")
            end
        end
        return original(env, nodes, finish, first)
    end
    W.calcs, W.original, W.hook = calcs, original, hook
    calcs.buildModListForNodeList = hook
    modLib.zhWeaponTrees = W
end

function W.uninstall()
    if modLib.zhWeaponTrees ~= W then return end
    if W.calcs.buildModListForNodeList == W.hook then W.calcs.buildModListForNodeList = W.original end
    modLib.zhWeaponTrees = nil
end

return W
