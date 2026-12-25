-- Headless regression, using the actual upstream solver and a disposable build.
-- The fixture can be a bare build. This test never needs any player gear.
return function(build, Preview, expectedDamage)
    local function compare(expected, actual)
        for _, key in ipairs({"CombinedDPS", "SquireActive", "SquireDPS", "TotalEHP", "Life", "Mana", "Str", "Dex",
                "Int", "FireResist", "ColdResist", "LightningResist"}) do
            local a, b = expected[key], actual[key]
            assert(a == b or a and b and math.abs(a-b) <= 1e-7 * math.max(1, math.abs(a)),
                "Gear preview mismatch for " .. key)
        end
    end
    local function ring(key, slot, mods)
        local item = new("Item"):Item("Rarity: RARE\nPreview\nGold Ring\n" .. mods)
        assert(item.base and item.type == "Ring" and not item.id)
        return {key = key, item = item, slot = slot}
    end
    local first = ring("first", "Ring 1", "+100 to maximum Life\n+10 to all Attributes")
    local second = ring("second", "Ring 2", "+75 to maximum Life\n+25 to Strength")
    local tab = build.itemsTab
    local slots, items = {}, {}
    for name, slot in pairs(tab.slots) do slots[name] = slot.selItemId end
    for id, item in pairs(tab.items) do items[id] = item.raw end
    local revision, group, dirty = build.outputRevision, build.mainSocketGroup, build.modFlag
    local _, reference = build.calcsTab:GetMiscCalculator()
    local initial = Preview.build(build, {})
    compare(reference, initial.calcsTab.mainOutput)
    local function advance(current, step, steps)
        local calculate = current.calcsTab:GetMiscCalculator()
        local output = calculate({repSlotName = step.slot, repItem = step.item}, false)
        step.squire = reference.SquireActive
        step.afterDps, step.afterEhp = expectedDamage(output,reference), output.TotalEHP
        local updated = Preview.build(build, steps)
        compare(output, updated.calcsTab.mainOutput)
        for _, choice in ipairs(steps) do
            local view = updated.itemsTab
            local id = view.slots[choice.slot].selItemId
            assert(id == view.activeItemSet[choice.slot].selItemId)
            assert(view.items[id] ~= choice.item and view.items[id].raw == choice.item.raw)
            assert(not choice.item.id, "Planning mutated a candidate")
        end
        return updated
    end
    local one = advance(initial, first, {first})
    advance(one, second, {first, second})
    compare(one.calcsTab.mainOutput, Preview.build(build, {first}).calcsTab.mainOutput)
    compare(reference, Preview.build(build, {}).calcsTab.mainOutput)
    assert(not pcall(Preview.build, build, {first, first}), "Duplicate plan was accepted")
    assert(not pcall(Preview.build, build, {{key="wrong", slot="Helmet", item=first.item}}))
    assert(not pcall(Preview.build, build, {{key="bad", slot="Ring 1", item=first.item, afterEhp=-1}}))
    assert(build.outputRevision == revision and build.mainSocketGroup == group and build.modFlag == dirty)
    for name, slot in pairs(tab.slots) do assert(slot.selItemId == slots[name]) end
    for id, item in pairs(tab.items) do assert(item.raw == items[id]) end
    for id in pairs(items) do assert(tab.items[id]) end
end
