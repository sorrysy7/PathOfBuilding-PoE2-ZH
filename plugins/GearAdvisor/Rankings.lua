-- Worn equipment and the two leaderboards share the same snapshot and one
-- calculator pass per (item, slot). No writes to main.uniqueDB or the build.
local Engine = LoadModule("Adapter/GearAdvisor/Engine")
local Rankings = {}

local function text(zh, en)
    return ZhCN and ZhCN.active == false and en or zh
end

local function finite(n)
    return type(n) == "number" and math.abs(n) < math.huge
end

-- "Contribution" is the loss on removing this item as a percentage of the
-- current total. It is descriptive only. Losing a weapon or dipping below a
-- resistance cap can make removal very different from replacing the item.
local function contribution(before, without)
    if finite(before) and before > 0 and finite(without) and without >= 0 then
        return (before - without) / before * 100
    end
end

local function library()
    local list = {}
    local function add(db, kind)
        for name, item in pairs(db.list) do
            -- Same obtainable filter as ItemDBControl, use the default
            -- variant and ranges already prepared by the game's item DB.
            if item.source ~= "No longer obtainable" and item.league ~= "Race Events" then
                list[#list+1] = { key=kind..":"..name, label=name, item=item, unique=kind=="unique" }
            end
        end
    end
    add(main.uniqueDB, "unique")
    add(main.rareDB, "rare")
    table.sort(list, function(a,b) return a.key < b.key end)
    return list
end

local function better(a, b, metric)
    if not b then return true end
    -- Never give an unusable replacement the top place solely because
    -- removing the primary skill or the off-hand increases another metric.
    if a.hard ~= b.hard then return not a.hard end
    local av,bv = a[metric] or -math.huge, b[metric] or -math.huge
    if av ~= bv then return av > bv end
    if (a.blocked == nil) ~= (b.blocked == nil) then return not a.blocked end
    local other = metric == "dps" and "ehp" or "dps"
    av,bv = a[other] or -math.huge, b[other] or -math.huge
    if av ~= bv then return av > bv end
    return a.key < b.key
end

function Rankings.sorted(slot, mode)
    local metric = mode == "defence" and "ehp" or "dps"
    local list = {}
    for i, row in ipairs(slot.unique) do list[i] = row end
    table.sort(list, function(a,b) return better(a,b,metric) end)
    return list
end

local function consider(slot, row, unique)
    if row.skillConflict then
        if unique then slot.filtered=slot.filtered+1 end
        return
    end
    if unique then slot.unique[#slot.unique+1] = row end
    if row.hard or not (row.dps or row.ehp) then return end
    slot.compared = slot.compared + 1
    if row.dps and better(row,slot.topDamage,"dps") then slot.topDamage = row end
    if row.ehp and better(row,slot.topDefence,"ehp") then slot.topDefence = row end
    -- Scoring may expose *potential* upgrades that would require other changes.
    -- Direct recommendations never include those rows.
    if row.blocked then return end
    slot.safeCount = slot.safeCount + 1
    if unique then
        if row.dps and row.dps>0 and better(row,slot.bestDamage,"dps") then slot.bestDamage = row end
        if row.ehp and row.ehp>0 and better(row,slot.bestDefence,"ehp") then slot.bestDefence = row end
    end
    if row.dps and row.ehp then
        local gain = (row.dps + row.ehp) / 2
        if gain > slot.gain then slot.gain,slot.best = gain,row end
    end
end

local function score(slot)
    if not slot.entry.current then
        if slot.entry.base == "Weapon 2" then
            slot.reason = text("副手空置", "Off hand empty")
        else
            slot.reason = text("空槽可补装备", "Empty slot")
        end
        return
    end
    -- Each axis has its own best comparison, including the current item.
    -- A score of 80 on an axis means the best comparison reaches 125% of
    -- our current value. The two maxima need not come from the same item.
    local damage, defence = slot.topDamage, slot.topDefence
    if damage then slot.damageScore = 10000 / (100 + math.max(0, damage.dps)) end
    if defence then slot.defenceScore = 10000 / (100 + math.max(0, defence.ehp)) end
    if damage and defence then
        slot.score = (slot.damageScore + slot.defenceScore) / 2
    else
        slot.score = slot.damageScore or slot.defenceScore
    end
    if not slot.score then
        slot.reason = text("无适配参照", "No baseline")
        return
    end
    local attack = damage and (not defence or damage.dps >= defence.ehp)
    local peak = attack and damage or defence
    if slot.best then
        slot.reason = slot.best.dps >= slot.best.ehp and text("优先提升伤害","Improve DPS")
            or text("优先提升生存","Improve EHP")
    elseif (attack and peak.dps or peak.ehp) <= 0 then
        slot.reason = text("建议保留","Keep")
    elseif peak.blocked then
        slot.reason = peak.blocked
    else
        slot.reason = attack and text("增伤会降生存","DPS trade-off") or text("增防会降伤害","EHP trade-off")
    end
    slot.score = math.floor(slot.score * 10 + 0.5) / 10
end

local function sortSlots(slots)
    table.sort(slots, function(a,b)
        if a.score ~= b.score then return (a.score or math.huge) < (b.score or math.huge) end
        if a.gain ~= b.gain then return a.gain > b.gain end
        return a.entry.name < b.entry.name
    end)
end

-- Only fill a gap in the database with a separately computed same-slot
-- rare. Keep these crafted references out of the unique leaderboards.
function Rankings.supplement(slots, slot, row)
    if slot.score ~= nil or not slot.entry.current or not row or row.slot ~= slot.entry.name
            or row.hard or not (row.dps or row.ehp) then return false end
    consider(slot, row, false)
    score(slot)
    slot.supplemented = true
    sortSlots(slots)
    return true
end

function Rankings.scan(build, report)
    local slots, plans, all = {}, {}, library()
    local done,total = 0,0
    for _,entry in ipairs(Engine.activeSlots(build)) do
        local queue = {}
        for _,candidate in ipairs(all) do
            if entry.current ~= candidate.item and Engine.fits(build.itemsTab,candidate.item,entry.name) then
                queue[#queue+1] = candidate
            end
        end
        plans[#plans+1] = { entry=entry, queue=queue }
        total = total + #queue + (entry.current and 1 or 0)
    end
    local calc,before = build.calcsTab:GetMiscCalculator()
    for _,plan in ipairs(plans) do
        local slot = { entry=plan.entry, unique={}, filtered=0, compared=0, safeCount=0, failed=0, gain=0 }
        local name = plan.entry.name
        if plan.entry.current then
            local ok,without = pcall(calc, { repSlotName=name }, false)
            if ok and type(without)=="table" then
                slot.dps = contribution(Engine.damage(before),Engine.damage(without,before))
                slot.ehp = contribution(before.TotalEHP,without.TotalEHP)
            end
            done = done + 1
            if report and #plan.queue>0 then report(done,total) end
        end
        for i,candidate in ipairs(plan.queue) do
            local ok,rows = pcall(Engine.evaluate,build,candidate,name)
            if ok and rows[1] then
                consider(slot,rows[1],candidate.unique)
            else
                slot.failed = slot.failed + 1
            end
            done = done + 1
            if report and i<#plan.queue then report(done,total) end
        end
        score(slot)
        slots[#slots+1] = slot
        if report then report(done,total,slots) end
    end
    sortSlots(slots)
    return slots
end

return Rankings
