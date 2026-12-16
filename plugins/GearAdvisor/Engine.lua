-- One candidate in one slot at a time. The caller owns the build preview.
-- Never equip anything, write to the item library or sort the caller's rows.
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

local function skillData(skill)
    local effect=skill and skill.activeEffect
    if not effect then return nil,{} end
    return effect.grantedEffect, effect.statSet and effect.statSet.skillFlags or {}
end

-- The text describes gem restrictions. The decision below uses the evaluated
-- skill, including support effects, granted skills and weapon exceptions.
function Engine.skillHint(build)
    local env=build.calcsTab.mainEnv
    local skill=env and env.player and env.player.mainSkill
    local gem,flags=skillData(skill)
    if not gem or skill.summonSkill or flags.shieldAttack then return end
    local meleeGrenade=skill.actor and skill.actor.grenadesUseMainHandMartialWeapon
        and skill.skillTypes and skill.skillTypes[SkillType.Grenade] and skill.skillTypes[SkillType.Attack]
    local allowed
    local function intersect(types)
        if not types then return end
        if not allowed then
            allowed={}
            for name,on in pairs(types) do if on then allowed[name]=true end end
        else
            for name in pairs(allowed) do if not types[name] then allowed[name]=nil end end
        end
    end
    if not meleeGrenade then intersect(gem.weaponTypes) end
    for _,effect in ipairs(skill.effectList or {}) do
        local mod=effect.grantedEffect
        if mod and mod.support then intersect(mod.weaponTypes) end
    end
    if not allowed or not next(allowed) then return end
    local function translate(name) return ZhCN and ZhCN.active and ZhCN.translate(name) or name end
    local names={}
    for name in pairs(allowed) do names[#names+1]=name end
    table.sort(names)
    for i,name in ipairs(names) do names[i]=translate(name) end
    return translate(gem.name)..text(" · 主手类型  "," · Main hand  ")..table.concat(names," / ")
end

local function lostSource(build,item,target)
    -- CALCULATOR does not rebuild item-granted skill groups like MAIN does.
    -- Do not rate a stale main skill after removing its source.
    local groups = build.skillsTab and build.skillsTab.socketGroupList
    local group = groups and groups[build.mainSocketGroup]
    if group and group.slot == target.name and group.sourceItem then
        local gem = group.gemList[1]
        local matched = false
        for _, grant in ipairs(item.grantedSkills or {}) do
            if gem and grant.skillId == gem.skillId and grant.level == gem.sourceLevel then
                matched = true
                break
            end
        end
        if not matched then return text("主技能来源改变", "Main skill changed") end
    end
end

local function weaponConflict(build,entry,skill,set)
    local env=build.calcsTab.mainEnv
    local current=env and env.player and env.player.mainSkill
    if not current then return end
    local before,old=skillData(current)
    local after,flags=skillData(skill)
    if not after or (before and before.id~=after.id) or (set and set~=env.weaponSet) then
        return text("主技能或武器组改变","Skill or weapon set changed")
    end
    if flags.disable or skill.disableReason then
        return text("武器不符合主技能要求","Incompatible with main skill")
    end
    if entry.base=="Weapon 1" and old.weapon1Attack and not flags.weapon1Attack then
        return text("主手不能用于主技能","Main hand cannot use this skill")
    end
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
                beforeDps = before.CombinedDPS, beforeEhp = before.TotalEHP,
                beforeHit = before.PhysicalMaximumHitTaken, beforeBlock = before.BlockChance,
                warnings = {},
            }
            -- Avoid Full DPS aggregation. The regular pass retains defence,
            -- equipment and gem requirements, unlike the accelerated passes.
            local ok, after, skill, set = pcall(calc, { repSlotName = entry.name, repItem = item }, false)
            if ok and type(after) == "table" then
                row.afterDps, row.afterEhp = after.CombinedDPS, after.TotalEHP
                row.afterHit, row.afterBlock = after.PhysicalMaximumHitTaken, after.BlockChance
                row.dps = change(row.beforeDps, row.afterDps)
                row.ehp = change(row.beforeEhp, row.afterEhp)
                local source=lostSource(build,item,entry)
                if entry.base=="Weapon 1" or entry.base=="Weapon 2" then
                    row.skillConflict=weaponConflict(build,entry,skill,set) or source
                end
                local incompatible = row.skillConflict or source or conflict(build, item, entry, active)
                if not incompatible and finite(before.CombinedDPS) and before.CombinedDPS > 0
                        and (not finite(after.CombinedDPS) or after.CombinedDPS <= 0) then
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
