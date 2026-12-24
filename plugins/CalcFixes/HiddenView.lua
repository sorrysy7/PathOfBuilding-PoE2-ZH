-- 0.28.0 passive tree presentation. The lock predicate is shared with the
-- allocator and calculator. Revealing a node never changes its prerequisites.
local support = [=[
local function zhTreeActive(spec)
    return modLib and modLib.zhTree and modLib.zhTree.enabled and spec.treeVersion == "1_0"
end
local function zhReveal(spec)
    return zhTreeActive(spec) and modLib.zhTree.showHidden
end
local function zhLock(spec, node, mode)
    if node and (node.unlockConstraint or node.variantRequirement) and zhTreeActive(spec) then
        return modLib.zhTree.lock(spec, node, mode)
    end
end
local function zhText(cn, en)
    if ZhCN.active then return cn end
    return en
end

-- The Warband choices share the same four positions. Preserve the engine's
-- single visible and interactive node per position. Search and tooltips can
-- still describe the choices behind it, without additional hit targets.
local function zhOtherChoices(spec, node)
    local req = node.variantRequirement
    local choices = {}
    for _,candidate in pairs(spec.nodes) do
        local r = candidate.variantRequirement
        if r and r.effectId and r.nodeId == req.nodeId and candidate.id ~= node.id
            and node.o == candidate.o and node.oidx == candidate.oidx then
            choices[#choices+1] = candidate
        end
    end
    table.sort(choices, function(a,b) return a.variantRequirement.effectId < b.variantRequirement.effectId end)
    return choices
end
local function zhAddChoices(tooltip, spec, node)
    if not node.variantRequirement or not zhReveal(spec) then return end
    local choices = zhOtherChoices(spec, node)
    if #choices == 0 then return end
    local parent = spec.tree.nodes[node.variantRequirement.nodeId]
    tooltip:AddSeparator(14)
    local function translate(s) return ZhCN.active and ZhCN.translate(s) or s end
    local source = parent and parent.dn and (translate(parent.dn).."  ·  ") or ""
    tooltip:AddLine(15, "^xE9BD80"..source..zhText("其他选择（未生效）", "Other choices (inactive)"))
    for _,other in ipairs(choices) do
        local title = other.dn
        for _,option in ipairs(parent and parent.options or {}) do
            if option.effectId == other.variantRequirement.effectId then
                title = translate(option.name).."  ·  "..translate(title)
                break
            end
        end
        tooltip:AddLine(15, "^xF8E6CA"..title)
        for _,line in ipairs(other.sd or {}) do tooltip:AddLine(14, "^xBEBEBE"..line) end
    end
end

-- At overview zoom use only the bronze frames. Add a small lock at the
-- lower right when the node is large enough to keep its icon legible.
local function zhDrawLock(view, x, y, r, hover)
    if hover then
        SetDrawColor(1, 0.78, 0.44)
        DrawImage(view.highlightRing, x - r*1.6, y - r*1.6, r*3.2, r*3.2)
    end
    if r >= 7 then
        local u = math.min(2, math.max(1, math.floor(r / 11)))
        x, y = m_floor(x + r*0.62), m_floor(y + r*0.62)
        SetDrawColor(0.08, 0.06, 0.04, 0.95)
        DrawImage(nil, x-5*u, y-6*u, 10*u, 11*u)
        SetDrawColor(1, 0.78, 0.44)
        DrawImage(nil, x-4*u, y-u, 8*u, 5*u)
        DrawImage(nil, x-3*u, y-4*u, 6*u, 3*u)
        DrawImage(nil, x-2*u, y-5*u, 4*u, u)
        SetDrawColor(0.08, 0.06, 0.04)
        DrawImage(nil, x-2*u, y-3*u, 4*u, 2*u)
        DrawImage(nil, x-u, y, 2*u, 2*u)
    end
    SetDrawColor(1,1,1)
end
]=]

return function(source)
    local function replace(marker, text, count)
        local chunks, pos = {}, 1
        for i = 1, count or 1 do
            local start, stop = source:find(marker, pos, true)
            assert(start, "HiddenView missing anchor "..marker)
            chunks[i] = source:sub(pos, start - 1)..text
            pos = stop + 1
        end
        assert(not source:find(marker, pos, true), "HiddenView repeated anchor "..marker)
        source = table.concat(chunks)..source:sub(pos)
    end
    local function before(marker, text) replace(marker, text.."\n"..marker) end
    before("local unseenPathHover = false", support)

    -- A locked icon must never steal a click from a visible, usable node.
    replace("hoverNode = node\n\t\t\t\t\tbreak", [=[
                    local reason = zhLock(spec, node)
                    if not reason then
                        hoverNode = node
                        break
                    elseif zhReveal(spec) or node.variantRequirement then
                        hoverNode = node
                    end]=])
    before("-- If hovering over a node, find the path", [=[
    local zhInspectOnly
    -- Ctrl+Shift clicks can target a different set than the toolbar.
    local zhClickMode = clickAllocMode and hoverNode and not hoverNode.alloc and not hoverNode.ascendancyName and clickAllocMode or nil
    if zhLock(spec, hoverNode, zhClickMode) then
        zhInspectOnly, hoverNode, treeClick = hoverNode, nil, nil
    end]=])
    before("-- Draw on the caller's sublayer", [=[
    if zhInspectOnly then hoverNode = zhInspectOnly end
    -- Cache only after click handling. Allocation and set changes can affect
    -- a node's lock state even during the same Draw call.
    local zhLocks = {}
    local function zhReason(node)
        if node and (node.unlockConstraint or node.variantRequirement) then
            if zhLocks[node] == nil then zhLocks[node] = zhLock(spec, node) or false end
            return zhLocks[node]
        end
    end]=])

    -- Keep the engine's original variant visibility and native link artwork.
    replace("elseif self:checkUnlockConstraints(build, node1) and self:checkUnlockConstraints(build, node2) then",
            "elseif zhReveal(spec) or self:checkUnlockConstraints(build, node1) and self:checkUnlockConstraints(build, node2) then")
    before("-- Convert vertex coordinates to screen-space", [=[
        local zhClosedLink = zhReason(node1) or zhReason(node2)
        if zhClosedLink then state = "Normal" end]=])
    before("local handleName = connector.assetNames[state]", [=[
        if zhClosedLink and not unseenPathHover then connector.colour = "^xBF9B6D" end]=])
    -- In hidden mode native unlock checks use all weapon sets together,
    -- which otherwise leaves orphaned links and search hits for other sets.
    before("if node.unlockConstraint then\n\t\t\tfor _, nodeId in ipairs(node.unlockConstraint.nodes) do", [=[
    if node.unlockConstraint and zhTreeActive(build.spec) then
        return not zhLock(build.spec, node)
    end]=])
    before("-- Determine the base and overlay images", [=[
        local zhClosed = zhReason(node)
        if zhClosed and node.unlockConstraint and not zhReveal(spec) and not unseenPathHover then
            goto continueNode
        end]=])
    replace("if self.showHeatMap or isAlloc or node == hoverNode or",
            'if zhClosed then state = "unalloc" elseif self.showHeatMap or isAlloc or node == hoverNode or')
    replace("elseif self:checkUnlockConstraints(build, node) then",
            "elseif zhReveal(spec) or self:checkUnlockConstraints(build, node) then", 3)
    replace("-- Determine color for the base artwork\n\t\tif self.showHeatMap then", [=[
        if zhClosed then
            SetDrawColor(node == hoverNode and "^xF4DDC1" or "^xA09990")
        elseif self.showHeatMap then]=])
    replace("if effect and not launch.devModeAlt", "if effect and not zhClosed and not launch.devModeAlt")
    replace("local shouldFadeOut = not self.showHeatMap", "local shouldFadeOut = not zhClosed and not self.showHeatMap")
    local overlay = "self:DrawAsset(overlayImage, scrX, scrY, scale)"
    -- Quest artwork has its own earlier DrawAsset call since 0.27. Match
    -- the normal overlay by the start-node tint reset that follows it.
    local reset = "\n\t\t\tif not self.showHeatMap and not launch.devModeAlt and not node.alloc"
    replace(overlay..reset, [=[
            if zhClosed then SetDrawColor(1, 0.70, 0.36) end
            ]=]..overlay..[=[

            if zhClosed then
                if node.x+node.size >= vpMinX and node.x-node.size <= vpMaxX
                    and node.y+node.size >= vpMinY and node.y-node.size <= vpMaxY then
                    zhDrawLock(self, scrX, scrY, node.size * scale, node == hoverNode)
                else
                    SetDrawColor(1,1,1)
                end
            end]=]..reset)
    replace("if node == hoverNode and (not node.unlockConstraint or self:checkUnlockConstraints(build, node))",
            "if node == hoverNode and (not node.unlockConstraint or zhReveal(spec) or self:checkUnlockConstraints(build, node))")
    replace("launch.devModeAlt, build.outputRevision, build.spec.allocMode)",
            "launch.devModeAlt, build.outputRevision, build.spec.allocMode, zhClosed, zhReveal(spec), ZhCN.generation)")
    before("-- Mod differences", [=[
    local zhWhy = zhLock(build.spec, node)
    if zhWhy then
        tooltip:AddSeparator(14)
        tooltip:AddLine(16, "^xFFCA81"..zhText("未解锁", "Locked"))
        tooltip:AddLine(15, "^7"..zhWhy)
        zhAddChoices(tooltip, build.spec, node)
        return
    end
    zhAddChoices(tooltip, build.spec, node)
    if node.unlockConstraint and zhTreeActive(build.spec) then
        tooltip:AddSeparator(14)
        if not node.alloc and not node.path then
            tooltip:AddLine(15, "^xFFCA81"..zhText("已解锁，当前没有可用路径。", "Unlocked, but no path is currently available."))
        else
            tooltip:AddLine(15, "^x89D5AB"..zhText("已满足解锁条件", "Unlock requirements met"))
        end
    end]=])

    -- Retain the normal bilingual search and all its pattern handling.
    before("-- Update cached node data", [=[
    local zhFilter = zhTreeActive(spec) and (zhReveal(spec) and 2 or 1) or 0
    if self.zhFilter ~= zhFilter or self.zhSpec ~= spec or
       (zhFilter > 0 and self.searchStr ~= "" and self.zhRevision ~= build.outputRevision) then
        self.searchStrCached = nil
    end
    self.zhFilter, self.zhSpec, self.zhRevision = zhFilter, spec, build.outputRevision]=])
    local hidden = "node.unlockConstraint and not self:checkUnlockConstraints(build, node) or node.variantRequirement and not build.spec:IsNodeVariantVisible(node)"
    replace("if "..hidden.." then", "if not zhReveal(build.spec) and ("..hidden..") then")
    before("function PassiveTreeViewClass:AddNodeName(tooltip, node, build)", [=[
local zhNativeMatch = PassiveTreeViewClass.DoesNodeMatchSearchParams
function PassiveTreeViewClass:DoesNodeMatchSearchParams(build, node)
    if not node.variantRequirement or not zhReveal(build.spec) then return zhNativeMatch(self, build, node) end
    if not build.spec:IsNodeVariantVisible(node) then return false end
    if zhNativeMatch(self, build, node) then return true end
    for _,other in ipairs(zhOtherChoices(build.spec, node)) do
        if zhNativeMatch(self, build, other) then return true end
    end
    return false
end]=])
    return source
end
