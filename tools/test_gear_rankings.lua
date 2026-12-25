-- Headless regression. Pass a fresh Preview.build(build, {}) after both
-- databases finish loading, and the bundled Rankings module. No player data
-- or names are printed, and the fixture need not have any equipped items.
return function(build, Rankings, expectedDamage)
    assert(not main.uniqueDB.loading and not main.rareDB.loading)
    local initial, raw = {}, {}
    for name,slot in pairs(build.itemsTab.slots) do initial[name] = slot.selItemId end
    for name,item in pairs(main.uniqueDB.list) do raw[name]=item.raw end
    local last, total, completed = 0, nil, 0
    local slots = Rankings.scan(build, function(i,count,partial)
        assert(i>=last and i<=count and (not total or total==count))
        last,total = i,count
        if partial then
            completed = completed+1
            assert(#partial==completed and partial[completed].reason)
        end
    end)
    assert(last==total and completed==#slots and #slots>0)
    local previous, n = 0, 0
    local calc,base = build.calcsTab:GetMiscCalculator()
    local function near(x,y)
        return x==y or (x and y and math.abs(x-y)<=1e-6*math.max(1,math.abs(x)))
    end
    for _,slot in ipairs(slots) do
        local name = slot.entry.name
        assert(slot.failed==0 and slot.compared>=slot.safeCount)
        if not slot.entry.current or slot.compared==0 then assert(not slot.score) end
        if slot.score then
            local function axis(r, field)
                if r then return 100 / (1+math.max(0,r[field])/100) end
            end
            local a,b=axis(slot.topDamage,"dps"),axis(slot.topDefence,"ehp")
            local score=a and b and (a+b)/2 or a or b
            assert(slot.score>=0 and slot.score<=100 and math.abs(slot.score-score)<=0.05001)
        end
        assert((slot.score or math.huge)>=previous)
        previous=slot.score or math.huge
        if slot.best then assert(not slot.best.blocked and slot.gain>0) end
        local found = {}
        for _,r in ipairs(slot.unique) do
            assert(r.slot==name and r.key:match("^unique:") and not found[r.key])
            assert(main.uniqueDB.list[r.label]==r.item)
            assert(r.item.source~="No longer obtainable" and r.item.league~="Race Events")
            assert(r.warnings[1]==r.blocked and (not r.hard or r.blocked))
            found[r.key]=true
            n=n+1
        end
        local filtered=0
        for label,item in pairs(main.uniqueDB.list) do
            if item.source~="No longer obtainable" and item.league~="Race Events"
                    and item.type~="Jewel" and not item.base.flask and not item.base.charm
                    and build.itemsTab:IsItemValidForSlot(item,name) then
                if not found["unique:"..label] then
                    assert(name:match("^Weapon [12]"),"Missing non-weapon unique")
                    local _,skill,set=calc({repSlotName=name,repItem=item},false)
                    local before=build.calcsTab.mainEnv.player.mainSkill.activeEffect
                    local after=assert(skill).activeEffect
                    local flags=after.statSet.skillFlags
                    local group=build.skillsTab.socketGroupList[build.mainSocketGroup]
                    assert((group and group.slot==name and group.sourceItem)
                        or flags.disable or skill.disableReason or before.grantedEffect.id~=after.grantedEffect.id
                        or set~=build.calcsTab.mainEnv.weaponSet or (name:match("^Weapon 1")
                        and before.statSet.skillFlags.weapon1Attack and not flags.weapon1Attack),
                        "Usable weapon omitted from list")
                    filtered=filtered+1
                end
            end
        end
        assert(filtered==slot.filtered)
        for _,mode in ipairs({"damage","defence"}) do
            local metric=mode=="damage" and "dps" or "ehp"
            local rows=Rankings.sorted(slot,mode)
            assert(#rows==#slot.unique)
            local limit,blocked,first=math.huge,false,nil
            for _,row in ipairs(rows) do
                if row.hard and not blocked then blocked=true limit=math.huge end
                local val=row[metric] or -math.huge
                assert(val<=limit and row.hard==blocked)
                limit=val
                if not row.blocked and val>0 and not first then first=row end
            end
            if mode=="damage" then assert(first==slot.bestDamage) else assert(first==slot.bestDefence) end
            if first then
                local direct=calc({repSlotName=name,repItem=first.item},false)
                assert(near(first.afterDps,expectedDamage(direct,base)) and near(first.afterEhp,direct.TotalEHP))
                assert(near(first.beforeHit,base.PhysicalMaximumHitTaken) and near(first.beforeBlock,base.BlockChance))
                assert(near(first.afterHit,direct.PhysicalMaximumHitTaken) and near(first.afterBlock,direct.BlockChance))
            end
        end
    end
    assert(n>0)
    for name,slot in pairs(build.itemsTab.slots) do assert(initial[name]==slot.selItemId) end
    for name,item in pairs(main.uniqueDB.list) do assert(raw[name]==item.raw) end
end
