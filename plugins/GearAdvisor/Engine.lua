-- One candidate in one slot at a time. The caller owns the build preview.
-- Never equip anything, write to the item library or sort the caller's rows.
local Weapons = LoadModule("Adapter/WeaponRules")
local Engine = {}

local function text(zh, en)
    return ZhCN and ZhCN.active == false and en or zh
end

-- Exclude flasks, charms, jewels, limbs and coins. Their activation and
-- socket rules are different from ordinary equipment replacement.
local slots = {
    { "Weapon 1", "主手" }, { "Weapon 2", "副手" },
    { "Helmet", "头盔" }, { "Body Armour", "胸甲" },
    { "Gloves", "手套" }, { "Boots", "鞋子" },
    { "Amulet", "项链" }, { "Belt", "腰带" },
    { "Ring 1", "戒指 1" }, { "Ring 2", "戒指 2" }, { "Ring 3", "戒指 3" },
}
local suffixes = { "", " Swap", " Set 3" }

local function finite(n)
    return type(n) == "number" and math.abs(n) < math.huge
end

-- A comparison always uses the same actor on both sides. A missing Squire
-- estimate must never fall through to the Knight's unrelated CombinedDPS.
function Engine.damage(out, before)
    if (before or out).SquireActive then
        if out.SquireActive and finite(out.SquireDPS) then return out.SquireDPS end
        return nil
    end
    return out.CombinedDPS
end

function Engine.skillHint(build)
    local out=build.calcsTab.mainOutput
    if not (out and out.SquireActive) then return Weapons.skillHint(build) end
end

function Engine.squireHint(out)
    local dps=Engine.damage(out)
    if not dps then
        return text("侍从伤害暂不可用，仍可比较骑士生存。","Squire DPS unavailable. Knight EHP only. ")
            ..(out.SquireNote or text("请按 F6 核对技能和武器。","Check skills and weapon in F6."))
    end
    local sample=out.SquireExample and text("（含示例装备）"," (example gear)") or ""
    local ehp=finite(out.TotalEHP) and ("%.0f"):format(out.TotalEHP) or "--"
    return text("侍从预估 DPS %.0f%s   ·   骑士有效生命 %s   ·   试穿骑士装备，侍从换装请按 F6",
        "Est. Squire DPS %.0f%s   ·   Knight EHP %s   ·   Knight gear only. F6 for Squire gear."):format(dps,sample,ehp)
end

local function change(before, after)
    if finite(before) and before > 0 and finite(after) and after >= 0 then
        local percent = (after - before) / before * 100
        if finite(percent) then return percent end
    end
end

-- The selected skill can use a different weapon set than the Items tab.
function Engine.activeSlots(build)
    local tab = build.itemsTab
    local env = build.calcsTab and build.calcsTab.mainEnv
    local set = env and env.weaponSet or tab.activeItemSet and tab.activeItemSet.weaponSet or 1
    local result = {}
    for _, spec in ipairs(slots) do
        local base = spec[1]
        local hand = base:match("^Weapon ")
        local name = hand and base .. (suffixes[set] or "") or base
        local slot = tab.slots[name]
        if slot and not slot.inactive and (not slot.weaponSet or slot.weaponSet == set)
                and (hand or slot.shown ~= false and (type(slot.shown) ~= "function" or slot.shown())) then
            local label = text(spec[2], base)
            if hand then
                label = text(spec[2] .. " " .. set .. "组", (base == "Weapon 1" and "Main " or "Off ") .. "S" .. set)
            end
            result[#result + 1] = {
                name = name, base = base, label = label, slot = slot,
                current = tab.items[slot.selItemId],
            }
        end
    end
    return result
end

function Engine.fits(tab, item, name, itemSet)
    if not item or not item.base or item.base.flask or item.base.charm or item.type == "Jewel" then
        return false
    end
    local ok, allowed = pcall(tab.IsItemValidForSlot, tab, item, name, itemSet)
    return ok and allowed
end

function Engine.candidates(build)
    local tab = build.itemsTab
    local active, worn, result = Engine.activeSlots(build), {}, {}
    for _, slot in pairs(tab.slots) do
        if slot.selItemId and slot.selItemId ~= 0 then worn[slot.selItemId] = true end
    end
    for id, item in pairs(tab.items) do
        if not worn[id] then
            for _, entry in ipairs(active) do
                if Engine.fits(tab, item, entry.name) then
                    result[#result + 1] = {
                        item = item, key = "item:" .. id,
                        label = item.name or item.baseName or item.type,
                    }
                    break
                end
            end
        end
    end
    table.sort(result, function(a, b)
        if a.label ~= b.label then return a.label < b.label end
        return a.key < b.key
    end)
    return result
end

local function disables(item, slot, otherSlot, otherItem)
    local mods = item.modList or item.slotModList and item.slotModList[slot.slotNum]
    for _, mod in ipairs(mods or {}) do
        for _, tag in ipairs(mod) do
            if tag.type == "DisablesItem" and tag.slotName == otherSlot
                    and (not tag.excludeItemType or tag.excludeItemType ~= otherItem.type) then
                return true
            end
        end
    end
    return false
end

local function conflict(build, item, target, active)
    local level = item.requirements and item.requirements.level
    if level and build.characterLevel and level > build.characterLevel then
        return text("角色等级不足", "Level too low")
    end
    if item.classRestriction and build.spec and item.classRestriction ~= build.spec.curClassName then
        return text("职业不符", "Wrong class")
    end
    local env = build.calcsTab.mainEnv
    if target.base == "Helmet" and env and env.modDB and env.modDB:Flag(nil, "CanNotUseHelm") then
        return text("不能穿戴头盔", "Helmet disabled")
    end
    for i, socket in ipairs(target.slot.jewelSocketList or {}) do
        local jewel = build.itemsTab.items[socket.selItemId]
        if jewel and not socket.inactive and (i > (item.jewelSocketCount or 0)
                or item.canSocketJewelBase and not item.canSocketJewelBase[jewel.baseName]) then
            return text("与已镶珠宝冲突", "Jewel conflict")
        end
    end
    for _, entry in ipairs(active) do
        if entry ~= target and entry.current then
            -- Validate the existing off-hand against the *proposed* main hand
            -- with upstream's own rules (including keystones and quivers).
            if target.base == "Weapon 1" and entry.base == "Weapon 2" then
                local tab = build.itemsTab
                local items = setmetatable({ [-1] = item }, { __index = tab.items })
                local view = setmetatable({ items = items }, { __index = tab })
                local itemSet = setmetatable({ [target.name] = { selItemId = -1 } }, { __index = tab.activeItemSet })
                if not Engine.fits(view, entry.current, entry.name, itemSet) then
                    return text("与副手冲突", "Off-hand conflict")
                end
            end
            if disables(item, target.slot, entry.base, entry.current)
                    or disables(entry.current, entry.slot, target.base, item) then
                return text("与已穿装备互斥", "Equipment conflict")
            end
        end
    end
end

local attributes = { { "Str", "力量" }, { "Dex", "敏捷" }, { "Int", "智慧" } }
local elements = { { "Fire", "火抗" }, { "Cold", "冰抗" }, { "Lightning", "电抗" } }

-- Keep all recoverable losses visible. Previous attribute or Spirit deficits
-- (e.g. unselected campaign rewards) must not disqualify unrelated upgrades.
local function constraints(before, after, warnings)
    for _, attr in ipairs(attributes) do
        local key = "Req" .. attr[1]
        local req, value = after[key], after[attr[1]]
        local prior = math.max(0, (before[key] or 0) - (before[attr[1]] or 0))
        if req and req > 0 and (not finite(value) or req - value > prior
                or value < req and req > (before[key] or 0)) then
            warnings[#warnings+1] = text(attr[2] .. "不足", "Low " .. attr[1])
        end
    end
    if after.SpiritUnreserved and after.SpiritUnreserved < math.min(0, before.SpiritUnreserved or 0) then
        warnings[#warnings+1] = text("精魂不足", "Low Spirit")
    end
    for _, elem in ipairs(elements) do
        local resist = elem[1] .. "Resist"
        -- PoB exposes effective resistance and the gap to the actual cap.
        -- Losing surplus resistance alone is fine. Never assume a 75% cap.
        local gap = "Missing" .. resist
        if finite(before[resist]) and (not finite(after[resist]) or after[resist] < before[resist]) then
            warnings[#warnings+1] = text(elem[2] .. "降低", elem[1] .. " res lower")
        elseif before[gap] == 0 and (after[gap] or 0) > 0 then
            warnings[#warnings+1] = text(elem[2] .. "未满", elem[1] .. " res uncapped")
        end
    end
end

function Engine.evaluate(build, candidate, slotName)
    local item, rows = candidate.item, {}
    local active = Engine.activeSlots(build)
    local calc, before = build.calcsTab:GetMiscCalculator()
    for _, entry in ipairs(active) do
        if (not slotName or slotName == entry.name) and entry.current ~= item
                and Engine.fits(build.itemsTab, item, entry.name) then
            local row = {
                key = candidate.key, item = item, label = candidate.label,
                slot = entry.name, slotLabel = entry.label,
                squire = before.SquireActive,
                beforeDps = Engine.damage(before), beforeEhp = before.TotalEHP,
                beforeHit = before.PhysicalMaximumHitTaken, beforeBlock = before.BlockChance,
                warnings = {},
            }
            -- Avoid Full DPS aggregation. The regular pass retains defence,
            -- equipment and gem requirements, unlike the accelerated passes.
            local ok, after, skill, set = pcall(calc, { repSlotName = entry.name, repItem = item }, false)
            if ok and type(after) == "table" then
                row.afterDps, row.afterEhp = Engine.damage(after,before), after.TotalEHP
                row.afterHit, row.afterBlock = after.PhysicalMaximumHitTaken, after.BlockChance
                row.dps = change(row.beforeDps, row.afterDps)
                row.ehp = change(row.beforeEhp, row.afterEhp)
                local source
                if row.squire then
                    -- This is the owner's weapon. Keep the normal item slot
                    -- and off-hand rules, not the Squire's attack restrictions.
                    if not after.SquireActive or set and set~=build.calcsTab.mainEnv.weaponSet then
                        row.skillConflict=text("侍从或武器组改变","Squire or weapon set changed")
                    elseif row.beforeDps and not row.afterDps then
                        source=after.SquireNote or text("侍从伤害不可用","Squire DPS unavailable")
                    end
                else
                    source=Weapons.lostSource(build,item,entry.name)
                    if entry.base=="Weapon 1" or entry.base=="Weapon 2" then
                        row.skillConflict=Weapons.conflict(build,entry.name,skill,set) or source
                    end
                end
                local incompatible = row.skillConflict or source or conflict(build, item, entry, active)
                if not row.squire and not incompatible and finite(row.beforeDps) and row.beforeDps > 0
                        and (not finite(row.afterDps) or row.afterDps <= 0) then
                    incompatible = text("主技能失效", "Main skill disabled")
                end
                row.hard = incompatible ~= nil
                row.warnings[1] = incompatible
                constraints(before, after, row.warnings)
            else
                row.hard = true
                row.warnings[1] = text("无法模拟该装备", "Simulation failed")
            end
            row.blocked = row.warnings[1]
            rows[#rows + 1] = row
        end
    end
    return rows
end

local function score(row, mode)
    if mode == "damage" then return row.dps end
    if mode == "defence" then return row.ehp end
    if mode == "value" and row.price and row.price > 0 and finite(row.dps) and finite(row.ehp) then
        -- Equal weighting, in percentage points per Divine. Keep losses.
        return (row.dps + row.ehp) / 2 / row.price
    end
end

function Engine.rank(rows, mode, budget, prices)
    local result, order = {}, {}
    for i, source in ipairs(rows) do
        local row = {}
        for key, value in pairs(source) do row[key] = value end
        local price = prices and prices[row.key]
        row.price = finite(price) and price >= 0 and price or nil
        local value = score(row, mode)
        row.score = finite(value) and value or 0
        row.reason = row.blocked
        if not row.reason then
            if (mode == "value" or budget ~= nil) and not row.price then
                row.reason = text("未填价格", "No price")
            elseif mode == "value" and row.price == 0 then
                row.reason = text("需正数价格", "Price must be positive")
            elseif budget ~= nil and row.price - budget > 1e-9 then
                row.reason = text("超出预算", "Over budget")
            elseif not finite(value) then
                row.reason = text("无有效基准", "No valid baseline")
            elseif value <= 0 then
                row.reason = text("无正收益", "No gain")
            end
        end
        result[i], order[row] = row, i
    end
    table.sort(result, function(a, b)
        if (a.reason == nil) ~= (b.reason == nil) then return a.reason == nil end
        if (a.blocked == nil) ~= (b.blocked == nil) then return a.blocked == nil end
        if a.score ~= b.score then return a.score > b.score end
        if a.price ~= b.price then return (a.price or math.huge) < (b.price or math.huge) end
        local other = mode == "damage" and "ehp" or "dps"
        if a[other] ~= b[other] then return (a[other] or -math.huge) > (b[other] or -math.huge) end
        return order[a] < order[b]
    end)
    return result
end

return Engine
