-- Rebuild a proposed loadout from the live build plus a list of chosen rows.
-- Only the upstream CALCULATOR path is used. SaveDB reparses live items and
-- CompareEntry changes UI state, so neither is suitable for a read-only plan.
local Engine = LoadModule("Adapter/GearAdvisor/Engine")
local Preview = {}

local function shallow(t)
    local copy = setmetatable(copyTable(t, true), getmetatable(t))
    if t.Object == t then copy.Object = copy end
    return copy
end

-- A ModList has class proxies and an actor back-reference. Copy just the
-- actual modifiers into a new native list instead of cloning its object graph.
local function copyMods(list)
    if not list then return end
    local result = new("ModList"):ModList()
    for i, mod in ipairs(list) do result[i] = copyTable(mod) end
    return result
end

-- CalcSetup can rebuild bonded modifiers, weapon/armour data and jewel flags.
-- Keep immutable bases and display text shared, never the mutable modifiers.
local function copyItem(item)
    local result = shallow(item)
    for _, field in ipairs({"weaponData", "armourData", "jewelData", "flaskData",
            "charmData", "requirements"}) do
        if item[field] then result[field] = copyTable(item[field]) end
    end
    result.modList, result.buffModList = copyMods(item.modList), copyMods(item.buffModList)
    if item.slotModList then
        result.slotModList = {}
        for i, list in pairs(item.slotModList) do result.slotModList[i] = copyMods(list) end
    end
    return result
end

local function copySkills(tab, build)
    local skills = shallow(tab)
    skills.build, skills.socketGroupList = build, {}
    for i, source in ipairs(tab.socketGroupList) do
        local group = shallow(source)
        skills.socketGroupList[i], group.gemList = group, {}
        for j, original in ipairs(source.gemList) do
            local gem = shallow(original)
            group.gemList[j] = gem
            -- Granted gems may change level. Companion calculations also
            -- update the display name nested inside a gem's display effect.
            if original.displayEffect then
                gem.displayEffect = shallow(original.displayEffect)
                if original.displayEffect.grantedEffect then
                    gem.displayEffect.grantedEffect = shallow(original.displayEffect.grantedEffect)
                end
            end
        end
    end
    return skills
end

local function copySpec(source, build)
    local spec = shallow(source)
    spec.build, spec.allocNodes = build, {}
    -- The engine rebuilds granted skills and weapon conditions on every
    -- visited node. Copy allocated nodes and any extra nodes reached by
    -- anoints and radius jewels, without traversing the whole passive tree.
    spec.nodes = setmetatable({}, {__index = function(nodes, id)
        local node = source.nodes[id]
        if not node then return end
        local private = setmetatable({grantedSkills = {}}, {__index = node})
        private.modList = copyMods(node.modList)
        if node.keystoneMod then private.keystoneMod = copyTable(node.keystoneMod) end
        nodes[id] = private
        return private
    end})
    for id in pairs(source.allocNodes) do spec.allocNodes[id] = assert(spec.nodes[id]) end
    return spec
end

local function copySlots(tab, build)
    local copy = shallow(tab)
    copy.build, copy.items, copy.slots, copy.orderedSlots = build, {}, {}, {}
    copy.activeItemSet = shallow(tab.activeItemSet)
    copy.itemSets = shallow(tab.itemSets)
    copy.itemSets[tab.activeItemSetId] = copy.activeItemSet
    for id, item in pairs(tab.items) do copy.items[id] = copyItem(item) end
    for name, slot in pairs(tab.slots) do
        copy.slots[name] = setmetatable({itemsTab = copy}, {__index = slot})
    end
    for i, slot in ipairs(tab.orderedSlots) do copy.orderedSlots[i] = copy.slots[slot.slotName] end
    return copy
end

local function checkMetric(actual, expected)
    if actual == expected then return end
    assert(type(actual) == "number" and type(expected) == "number"
        and math.abs(expected) < math.huge
        and math.abs(actual - expected) <= 1e-7 * math.max(1, math.abs(expected)),
        "Preview differs from upstream calculation")
end

function Preview.build(original, steps)
    local live = original.calcsTab
    local build = {
        zhSquireSource = original.zhSquireSource or original,
        mainSocketGroup = original.mainSocketGroup, characterLevel = original.characterLevel,
        outputRevision = original.outputRevision, data = original.data, configTab = original.configTab,
        partyTab = original.partyTab, spectreList = original.spectreList, beastList = original.beastList,
        calcsTab = {input = shallow(live.input), mainEnv = shallow(live.mainEnv)},
    }
    build.calcsTab.mainEnv.itemWarnings = {}
    build.spec = copySpec(original.spec, build)
    build.skillsTab = copySkills(original.skillsTab, build)
    local tab = copySlots(original.itemsTab, build)
    build.itemsTab = tab
    local used, locked = {}, {}
    local nextID = 1
    for _, step in ipairs(steps) do
        local slot = assert(tab.slots[step.slot], "Missing preview slot")
        assert(not step.reason and not step.blocked and not used[step.key] and not locked[step.slot])
        assert(not slot.inactive and (not slot.weaponSet or slot.weaponSet == live.mainEnv.weaponSet))
        if step.slot == "Ring 3" then assert(slot.shown(), "Third ring not unlocked") end
        assert(tab:IsItemValidForSlot(step.item, step.slot), "Invalid item for slot")
        used[step.key], locked[step.slot] = true, true
        while tab.items[nextID] do nextID = nextID + 1 end
        local item = copyItem(step.item)
        item.id, tab.items[nextID] = nextID, item
        tab.activeItemSet[step.slot] = shallow(tab.activeItemSet[step.slot])
        slot.selItemId, tab.activeItemSet[step.slot].selItemId = nextID, nextID
        local other = step.slot:gsub("^Weapon 1", "Weapon 2")
        if other ~= step.slot then
            local offhand = tab.items[tab.slots[other].selItemId]
            assert(not offhand or tab:IsItemValidForSlot(offhand, other), "Incompatible off-hand")
        end
    end
    local calc, base = live.calcs.getMiscCalculator(build)
    -- Never accumulate percentages or continue a chain on a shifted baseline.
    local last = steps[#steps]
    if last then
        assert((not not base.SquireActive)==(not not last.squire), "Preview actor changed")
        if last.afterDps then checkMetric(Engine.damage(base), last.afterDps) end
        if last.afterEhp then checkMetric(base.TotalEHP, last.afterEhp) end
    else
        local _, reference = live:GetMiscCalculator()
        assert((not not base.SquireActive)==(not not reference.SquireActive), "Preview actor changed")
        checkMetric(Engine.damage(base), Engine.damage(reference))
        for _, key in ipairs({"TotalEHP", "Str", "Dex", "Int",
                "FireResist", "ColdResist", "LightningResist"}) do
            checkMetric(base[key], reference[key])
        end
    end
    local function simulate(override, fullDPS)
        local request = shallow(override)
        if request.repItem then request.repItem = copyItem(request.repItem) end
        if fullDPS==false and request.repItem and request.repSlotName and request.repSlotName:match("^Weapon [12]") then
            -- Same non-Full-DPS pass as Modules/Calcs.getMiscCalculator. Keep
            -- the evaluated skill flags as well as the numerical output.
            local env=live.calcs.initEnv(build,"CALCULATOR",request)
            env.triggerSourceCache={}
            live.calcs.perform(env)
            return env.player.output,env.player.mainSkill,env.weaponSet
        end
        return calc(request, fullDPS)
    end
    build.calcsTab.mainOutput = base
    function build.calcsTab:GetMiscCalculator() return simulate, base end
    return build
end

return Preview
