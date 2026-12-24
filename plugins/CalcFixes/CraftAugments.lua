-- Socket edits are made on private native Items. Only the stock Items tab's
-- Save/Add button or an explicit confirmation in the equipment panel commits.
-- Never append rune text as explicit modifiers: the engine already resolves
-- slot, local modifiers, socket effects and bonded state from the named runes.
local Regalia = LoadModule("Adapter/CalcFixes/CraftRegalia")
local A = {}
local function L(zh, en) return ZhCN.active and zh or en end
local NONE = "None"
local BLADES = "Ancient Rune of Blades"

-- socketLimit includes exceptional outcomes, not the number granted by
-- corruption. Use the rolled base/unique as the anchor, never the current
-- socket count (otherwise repeatedly clicking the button would stack).
local function limits(item)
    if not item or not item.base then return 0,0 end
    local base,mods=item.base,item.baseModList
    -- Bejewelled two-handed swords have separate augment and jewel limits.
    -- A jewel is never an augment. Unknown jewel-only items remain locked.
    local mixed=(base.jewelSocketLimit or 0)>0 and (base.socketLimit or 0)>0
    if (mods and mods:Flag(nil,"NoSockets")) or ((item.jewelSocketCount or 0)>0 and not mixed) then return 0,0 end
    local fixed=mods and mods:Sum("BASE",nil,"SocketCount") or 0
    local template=item:GetUniqueDBItem()
    if template then
        if (template.jewelSocketCount or 0)>0 and not mixed then return 0,0 end
        fixed=math.max(fixed,template.itemSocketCount or 0)
    end
    local additional=0
    for _,lines in ipairs({item.implicitModLines or {},item.explicitModLines or {}}) do
        for _,line in ipairs(lines) do
            if not line.disabled and item:CheckModLineVariant(line) then
                local text=line.line or ""
                if text=="Has no Sockets" or text=="Has no Augment Sockets" then return 0,0 end
                local n=text:match("^Has (%d+) Augment Sockets?$") or text:match("^Has (%d+) Sockets?$")
                if n then fixed=math.max(fixed,tonumber(n)) end
                additional=additional+(tonumber(text:match("^%+(%d+) to maximum Sockets?$")) or 0)
            end
        end
    end
    local hard=base.socketLimit or (item.socketedAugmentTypeOverride and 1)
        or (base.type=="Trap" and base.weapon and 2) or 0
    local n=(base.type=="Body Armour" or base.tags.twohand or base.tags.two_hand_weapon) and 2 or 1
    local ordinary=math.max(fixed,math.min(n,hard))+additional
    return math.min(6,ordinary), math.min(6,math.max(fixed,hard))
end

function A.corruptLimit(item)
    local ordinary=limits(item)
    if ordinary==0 then return 0 end
    return math.min(6,ordinary+1)
end

function A.canCorrupt(item)
    return not not (item and item.base and not (item.mirrored or item.sanctified or item.doubleCorrupted)
        and (item.itemSocketCount or 0)<A.corruptLimit(item))
end

local function capacity(item,extra)
    if not item or not item.base then return 0 end
    local n=item.itemSocketCount or 0
    if item.mirrored or item.sanctified or item.doubleCorrupted then return n end
    local ordinary,hard=limits(item)
    if ordinary==0 then return n end
    local limit=item.corrupted and ordinary+1 or extra and hard or ordinary
    return math.min(6,math.max(n,limit))
end

function A.capacity(item) return capacity(item,false) end
function A.ceiling(item) return capacity(item,true) end

-- BuildRaw can refresh display scalars. Protect the live rune lines before
-- serializing. Preserve the native ID for Save, weapon slot and undo history.
-- A native LevelReq is the item's own requirement. ParseRaw takes the
-- maximum with the socketed augment level. Persisting that maximum as the
-- item's new minimum makes a removed high-level rune impossible to undo.
local function runeRaisedLevel(req)
    return req and req.runeLevel and req.naturalLevel and req.level == req.runeLevel
        and req.level > req.naturalLevel
end

local function duplicate(item)
    local source = setmetatable(copyTable(item, true), getmetatable(item))
    source.Object = source
    if runeRaisedLevel(item.requirements) then
        source.requirements = copyTable(item.requirements, true)
        source.requirements.level = source.requirements.naturalLevel
    end
    source.runeModLines = {}
    for i, line in ipairs(item.runeModLines) do source.runeModLines[i] = copyTable(line, true) end
    local copy = new("Item"):Item(source:BuildRaw())
    if copy.base ~= item.base or copy.rarity ~= item.rarity then return end
    copy.id = item.id
    copy:BuildModList()
    return copy
end

function A.clone(item)
    local ok, copy = pcall(duplicate, item)
    if ok and copy then return copy end
    return nil, L("未能保留原装备底材", "Could not preserve the base item")
end

local function entry(name)
    local rune = data.itemMods.Runes[name]
    return rune and select(2, next(rune))
end

-- A limitId can be shared by multiple named augments. Never include the
-- candidate slot twice, nor count a weapon from a different weapon set.
local function counts(build, item, index, slotName)
    local tab, totals = build.itemsTab, {}
    local slot = tab.slots[slotName or tab:GetComparisonSlotNameForItem(item)]
    local env = build.calcsTab and build.calcsTab.mainEnv
    local set = slot and slot.weaponSet or env and env.weaponSet or tab.activeItemSet.weaponSet
    -- The editor retains items disabled by another slot. Use the engine's
    -- effective slots only when its calculation describes this weapon set.
    local equipped = env and env.weaponSet == set and env.player and env.player.itemList
    local function count(name)
        local mod = entry(name)
        if mod and mod.limit then
            local key = mod.limitId or name
            totals[key] = (totals[key] or 0) + 1
        end
    end
    local function add(gear, skip)
        if not gear then return end
        for i = 1, gear.itemSocketCount do
            if i ~= skip then count(gear.runes[i]) end
        end
    end
    add(item, index)
    for _, other in ipairs(tab.orderedSlots) do
        if other ~= slot and not other.inactive and (not other.weaponSet or other.weaponSet == set)
            and (not equipped or equipped[baseWeaponSlotName(other.slotName)])
            and (other.slotName ~= "Ring 3" or env and env.modDB:Flag(nil, "AdditionalRingSlot")) then
            add(tab.items[other.selItemId])
        end
    end
    if env and env.modDB:Flag(nil, "SocketRunesOnCharacter") then
        for _, chakra in pairs(tab.runeSlots) do
            local selected = chakra:GetSelValue()
            if selected then count(selected.name) end
        end
    end
    return totals
end

-- These entries in ModRunes perform a one-time craft. Merely equipping
-- them would leave the wrong item, sockets, tiers or elemental modifiers.
-- Preserve imported results, but don't offer a bogus simulation.
local craftOnly = {
    ["Aldur's Legacy"]=true, ["Masterwork Rune"]=true, ["Cadigan's Epiphany"]=true,
    ["Passion of Aldur"]=true, ["Breath of Aldur"]=true, ["Ire of Aldur"]=true, ["Betrayal of Aldur"]=true,
}

local function valid(build, item, row, totals)
    if row.name == NONE then return true end
    if row.name == Regalia.marker then return Regalia.is(item) end
    if craftOnly[row.name] then return false end
    if (item.rarity == "UNIQUE" or item.rarity == "RELIC") and row.name == "Legacy of " .. (item.title or "") then return false end
    if row.req and row.req > build.characterLevel then return false end
    local def = data.itemMods.Runes[row.name][row.slot]
    if (item.corrupted or item.sanctified) and not def.canSocketInCorruptedSanctified then return false end
    return not def.limit or (totals[def.limitId or row.name] or 0) < def.limit
end

local types = {
    Rune = "符文", SoulCore = "灵核", Idol = "雕像",
    AbyssalEye = "深渊之眼", CongealedMist = "凝结迷雾",
}

local function label(row)
    if row.name == NONE then return L("空孔（卸下）", "Empty socket (remove)") end
    if row.name == Regalia.marker then return L("已镶嵌（仅计华服词缀）","Filled (chest bonuses only)") end
    local name = ZhCN.active and ZhCN.translate(row.name) or row.name
    if name == row.name and ZhCN.active and types[row.type] then name = types[row.type] .. " · " .. name end
    local effect = row.label or row.lines[1] or ""
    if ZhCN.active then effect = ZhCN.translate(effect) end
    return name .. "   " .. effect
end

local function indexed(tab, item)
    local rows, byName = tab:GetValidRunesForItem(item), {}
    for _, row in ipairs(rows) do byName[row.name] = row end
    -- ItemsTab caches its rows at startup. Ask the stock filter for its
    -- original 'sword' row when the data fallback below is actually needed.
    local base, kind = item:GetSocketedAugmentTypes()
    local blades = data.itemMods.Runes[BLADES]
    if base == "weapon" and (kind == "one hand sword" or kind == "two hand sword")
        and blades and blades.sword and blades[kind] == blades.sword and not byName[BLADES] then
        local sword = setmetatable({GetSocketedAugmentTypes=function() return base,"sword" end}, {__index=item})
        for _, row in ipairs(tab:GetValidRunesForItem(sword)) do
            if row.name == BLADES then
                byName[BLADES], rows[#rows+1] = row, row
                break
            end
        end
    end
    if Regalia.is(item) then
        local row={name=Regalia.marker,lines={}}
        table.insert(rows, math.min(2,#rows+1), row)
        byName[row.name]=row
    end
    return rows, byName
end

-- Never silently clear a legacy rune name, unsupported imported lines or a
-- socket-bound augment when inspecting an item. Some imports have only lines.
local function lockReason(item, byName, index)
    if item.mirrored then return L("镜像物品不可编辑", "Mirrored item") end
    local named = false
    for i = 1, item.itemSocketCount do
        local name = item.runes[i]
        if name and name ~= NONE then
            named = true
            if not byName[name] then return L("保留未识别的增幅器", "Unrecognized augment preserved") end
            if index == i and byName[name].isSocketBound then
                return L("此增幅器已绑定孔位", "Socket-bound augment")
            end
        end
    end
    if not named and #item.runeModLines > 0 then
        return L("保留未识别的镶嵌词缀", "Unidentified socket modifiers preserved")
    end
end

local function choices(build, item, index, slot, rows, byName)
    local current = item.runes[index] or NONE
    local why = lockReason(item, byName, index)
    if why then
        local row = byName[current]
        return {{name=current, label=row and label(row) or current, lines=row and row.lines or {}, locked=why}}, why
    end
    local totals, list = counts(build, item, index, slot), {}
    for _, row in ipairs(rows) do
        if row.name == current or valid(build, item, row, totals) then
            local out = copyTable(row, true)
            out.label = label(row)
            out.searchFilter = out.label .. " " .. row.name
            list[#list+1] = out
        end
    end
    return list
end

function A.list(build, item, index, slotName)
    if not item or type(index) ~= "number" or index < 1 or index > item.itemSocketCount or index % 1 ~= 0 then
        return {}, L("请先添加孔位", "Add a socket first")
    end
    return choices(build, item, index, slotName, indexed(build.itemsTab, item))
end

local function rebuild(item, count, index, name, corrupt)
    local copy, err = A.clone(item)
    if not copy then return nil, err end
    if corrupt then copy.corrupted=true end
    if index then copy.runes[index] = name end
    for i = copy.itemSocketCount, count + 1, -1 do copy.runes[i] = nil end
    for i = 1, count do copy.runes[i] = copy.runes[i] or NONE end
    copy.itemSocketCount = count
    -- Reparse once using the upstream representation. Existing disabled
    -- modifier rows stay disabled whenever that stat is still present.
    local disabled = {}
    -- A Soul Core and a Rune may have the same text and different rolls.
    -- Consume one toggle per disabled line, never all lines of that stat.
    local function key(line)
        return (line.augmentType or "") .. ":" .. line.line:gsub("%d+%.?%d*", "#")
    end
    for _, line in ipairs(copy.runeModLines) do
        if line.disabled then
            local k = key(line)
            disabled[k] = (disabled[k] or 0) + 1
        end
    end
    copy:UpdateRunes()
    for _, line in ipairs(copy.runeModLines) do
        local k = key(line)
        if (disabled[k] or 0) > 0 then
            line.disabled = true
            disabled[k] = disabled[k] - 1
        end
    end
    copy:BuildAndParseRaw()
    if copy.base ~= item.base or copy.itemSocketCount ~= count
        or (copy.jewelSocketCount or 0) ~= (item.jewelSocketCount or 0)
        or (index and copy.runes[index] ~= name) then
        return nil, L("原版未能保留孔位", "Socket did not survive parsing")
    end
    return copy
end

local function safeRebuild(...)
    local ok, item, err = pcall(rebuild, ...)
    if ok then return item, err end
    return nil, L("此组合无法解析，请换一个增幅器", "Could not parse this combination")
end

function A.change(build, item, index, name, slotName)
    if not item or type(index) ~= "number" or index < 1 or index > item.itemSocketCount or index % 1 ~= 0 then
        return nil, L("请先添加孔位", "Add a socket first")
    end
    local _, byName = indexed(build.itemsTab, item)
    local why = lockReason(item, byName, index)
    if why then return nil, why end
    local row = byName[name]
    if not row or not valid(build, item, row, counts(build, item, index, slotName)) then
        return nil, L("部位、等级或数量限制不符", "Incompatible slot, level or limit")
    end
    return safeRebuild(item, item.itemSocketCount, index, name)
end

-- Simulate one specific Vaal outcome. Normal sockets are prepared first.
-- No new socket counts as filled until the user actually picks an augment.
function A.corrupt(build,item)
    if not A.canCorrupt(item) then return nil,L("无法再追加腐化孔","No further corruption socket") end
    local _,byName=indexed(build.itemsTab,item)
    local why=lockReason(item,byName)
    if why then return nil,why end
    local copy,err=safeRebuild(item,A.corruptLimit(item),nil,nil,true)
    if not copy or not copy.corrupted then return nil,err or L("未能保留腐化状态","Corruption not preserved") end
    for i=1,item.itemSocketCount do
        if (item.runes[i] or NONE)~=copy.runes[i] then return nil,L("原有增幅器发生变化","Existing augment changed") end
    end
    return copy
end

function A.resize(build, item, count, extra)
    if item and item.corrupted and A.canCorrupt(item) and count==A.corruptLimit(item) then
        return A.corrupt(build,item)
    end
    if not item or capacity(item, extra) == 0 or type(count) ~= "number" or count < 0 or count % 1 ~= 0 or count > capacity(item, extra) then
        return nil, L("超过该装备可用孔位", "Socket limit exceeded")
    end
    if item.corrupted or item.sanctified or item.mirrored then
        return nil, L("此物品的孔数已锁定", "Socket count is locked")
    end
    local _, byName = indexed(build.itemsTab, item)
    local why = lockReason(item, byName)
    if why then return nil, why end
    for i = count + 1, item.itemSocketCount do
        if item.runes[i] and item.runes[i] ~= NONE then
            return nil, L("请先卸下末孔的增幅器", "Remove the last augment first")
        end
    end
    return safeRebuild(item, count)
end

-- The stock dropdown appends the new line as an explicit affix when
-- hovering. Compare two complete items in the same slot instead, so removing
-- the old augment, duplicate stats, local effects and bonded stats all count.
function A.compare(build, item, changed, slotName)
    local tab = build.itemsTab
    slotName = slotName or tab:GetComparisonSlotNameForItem(item)
    local slot = tab.slots[slotName]
    if not slot or slot.inactive or (slot.weaponSet and slot.weaponSet ~= build.calcsTab.mainEnv.weaponSet) then
        return nil, nil, L("请切换到对应武器组查看变化", "Switch weapon set to compare")
    end
    local calc = build.calcsTab:GetMiscCalculator()
    local old = calc({repSlotName=slotName, repItem=item}, false)
    local new = calc({repSlotName=slotName, repItem=changed}, false)
    return old, new
end

local function tooltipFor(tab, index)
    local last, raw, rev, cache
    return function(tip, mode, _, row)
        local item, build = tab.displayItem, tab.build
        tip:Clear()
        if not row or not item then return end
        local name = (row.name == NONE or row.name==Regalia.marker) and label(row) or ZhCN.active and ZhCN.translate(row.name) or row.name
        tip:AddLine(16, "^7" .. name)
        -- Prefix the English name so the global drawing hook will not
        -- translate it back into the same Chinese title a second time.
        if row.name == Regalia.marker then
            tip:AddLine(14, "^8"..L("旧档缺少名称时使用。增幅器自身属性不计入。","For missing names. No augment stats are added."))
        elseif row.name ~= NONE and name ~= row.name then tip:AddLine(14, "^8原名  " .. row.name) end
        if row.req and row.req > 1 then tip:AddLine(14, "^7" .. L("需求等级 ", "Requires level ") .. row.req) end
        if row.limit then tip:AddLine(14, "^7" .. L("装备总上限 ", "Equipment limit ") .. row.limit) end
        if row.isSocketBound then tip:AddLine(14, "^xFFD26A" .. L("镶嵌后绑定孔位", "Binds to socket")) end
        local unsupported
        for n, line in ipairs(row.lines) do
            if line ~= NONE then
                local mod = row.modLines and row.modLines[n]
                local mods, extra = modLib.parseMod(mod and mod.line or line)
                if not mods or extra then unsupported = true end
                tip:AddLine(14, ((mods and not extra) and colorCodes.MAGIC or colorCodes.UNSUPPORTED) .. line)
            end
        end
        if unsupported then tip:AddLine(14, "^xFFD26A" .. L("红色词缀可能未完整计入", "Red modifiers may be partly unsupported")) end
        if row.locked then tip:AddLine(14, "^xFFD26A" .. row.locked) return end
        if row.name == (item.runes[index] or NONE) then return end
        if last ~= item or raw ~= item.raw or rev ~= build.outputRevision then
            last, raw, rev, cache = item, item.raw, build.outputRevision, {}
        end
        local result = cache[row.name]
        if not result then
            local candidate, why = A.change(build, item, index, row.name)
            result = {true, nil, nil, why}
            if candidate then result = {pcall(A.compare, build, item, candidate)} end
            cache[row.name] = result
        end
        if result[1] and result[2] and result[3] then
            build:AddStatComparesToTooltip(tip, result[2], result[3],
                L("\n^7仅更换此孔的变化", "\n^7Replacing only this socket"))
        else
            tip:AddLine(14, "^xFFD26A" .. (result[4] or L("当前无法预览", "Preview unavailable")))
        end
    end
end

local function preserveRequirements(save)
    return function(tab, xml)
        -- Save reparses the native item, restoring the effective requirement
        -- from the named sockets. Restore original values even on save failure.
        local adjusted = {}
        for _, item in pairs(tab.items) do
            local req = item.requirements
            if runeRaisedLevel(req) then
                adjusted[item] = req.level
                req.level = req.naturalLevel
            end
        end
        local ok, result = pcall(save, tab, xml)
        for item, level in pairs(adjusted) do item.requirements.level = level end
        if not ok then error(result, 0) end
        return result
    end
end

local function update(tab)
    local item, c, state = tab.displayItem, tab.controls, tab.zhCraftAugments
    state.message, state.language, state.generation = nil, ZhCN.active, ZhCN.generation
    if not item or item.itemSocketCount == 0 then return end
    local rows, byName = indexed(tab, item)
    for i = 1, math.min(6, item.itemSocketCount) do
        local drop = c["displayItemRune"..i]
        drop.list = choices(tab.build, item, i, nil, rows, byName)
        drop.selIndex = 1
        drop:SelByValue(item.runes[i] or NONE, "name")
        drop:CheckDroppedWidth(false)
    end
end

-- Install per Items tab, never on the engine's item class or calculator.
function A.install(build)
    local tab = build and build.itemsTab
    if not tab or not tab.controls or not tab.controls.displayItemRune6 then return false end
    if tab.zhCraftAugments then
        if tab.zhCraftAugments.language ~= ZhCN.active or tab.zhCraftAugments.generation ~= ZhCN.generation then update(tab) end
        return true
    end
    local c, state = tab.controls, {restore={}}
    tab.zhCraftAugments = state
    local function patch(obj, key, value)
        local prior = rawget(obj, key)
        state.restore[#state.restore+1] = function()
            if obj[key] == value then obj[key] = prior end
        end
        obj[key] = value
    end
    if build.importTab and build.importTab.ImportItem then
        local import=build.importTab.ImportItem
        patch(build.importTab,"ImportItem",function(t,input,...)
            return import(t,Regalia.import(input),...)
        end)
    end

    local tooltip=tab.AddItemTooltip
    patch(tab,"AddItemTooltip",function(t,tip,item,...)
        local result=tooltip(t,tip,item,...)
        if Regalia.is(item) then
            tip:AddSeparator(10)
            tip:AddLine(14,"^xE5C484"..Regalia.describe(item))
            if Regalia.count(item)==0 then
                tip:AddLine(14,"^8"..L("空孔不提供加成。旧档可在增幅器试算中补记。","Empty sockets give no bonus. Check missing sockets in Compare augments."))
            elseif isValueInArray(item.runes,Regalia.marker) then
                tip:AddLine(14,"^8"..L("补记孔仅计华服词缀，未计增幅器自身效果。","Count-only sockets grant chest bonuses without augment stats."))
            end
        end
        return result
    end)

    local function edit(copy, err)
        if copy then
            tab:SetDisplayItem(copy)
        else
            tab:UpdateRuneControls()
            c.displayItemSocketRuneEdit:SetText(tab.displayItem.itemSocketCount)
            state.message = err
        end
    end
    -- Only fill the missing data keys. Native Item:UpdateRunes remains the
    -- sole source of stats and bonded lines, including after an XML reload.
    local blades = data.itemMods.Runes[BLADES]
    if blades and blades.sword and not blades.weapon and not blades["one hand sword"] and not blades["two hand sword"] then
        local aliases = copyTable(blades, true)
        aliases["one hand sword"], aliases["two hand sword"] = blades.sword, blades.sword
        patch(data.itemMods.Runes, BLADES, aliases)
        local function refreshBlades()
            for _, item in pairs(tab.items) do
                if item.base and isValueInArray(item.runes, BLADES)
                    and aliases[select(2,item:GetSocketedAugmentTypes())] then
                    -- Refresh only the rune lines. Leave any in-memory
                    -- variant, ranges or disabled affixes untouched.
                    local rebuilt = A.clone(item)
                    if rebuilt then
                        item.runeModLines = rebuilt.runeModLines
                        item:BuildModList()
                        if build.itemsTab == tab then build.buildFlag = true end
                    end
                end
            end
        end
        refreshBlades()
        state.restore[#state.restore+1] = refreshBlades
    end
    -- 0.26.0 initializes brand new crafted items with the entire exceptional
    -- limit. Only change that particular Create callback. Imports, clipboard
    -- items and existing equipment must keep all their original sockets.
    local editor=tab.EditDisplayItemText
    patch(tab,"EditDisplayItemText",function(t,...)
        editor(t,...)
        local popup=main.popups[1]
        local box=popup and popup.controls.edit
        if box and box.pasteFilter==sanitiseText then
            box.pasteFilter=function(raw) return sanitiseText(Regalia.raw(raw)) end
        end
    end)
    local craft,display=tab.CraftItem,tab.SetDisplayItem
    patch(tab,"CraftItem",function(t,...)
        craft(t,...)
        local popup=main.popups[1]
        local save=popup and popup.controls.save
        if not save or not popup.controls.base then return end
        local create=save.onClick
        save.onClick=function(...)
            state.creating=true
            local ok,err=pcall(create,...)
            state.creating=nil
            if not ok then error(err,0) end
        end
    end)
    patch(tab,"SetDisplayItem",function(t,item,...)
        if state.creating and item and item.base and not item.id and not item.corrupted then
            local ordinary=limits(item)
            if ordinary~=item.itemSocketCount and (item.jewelSocketCount or 0)==0 then
                item=A.resize(build,item,ordinary) or item
            end
        end
        return display(t,item,...)
    end)
    patch(tab, "Save", preserveRequirements(tab.Save))
    patch(tab, "UpdateRuneControls", update)
    local nativeShown = c.displayItemSocketRune.shown
    local function shown()
        return A.capacity(tab.displayItem)>0 or (nativeShown() and (tab.displayItem.jewelSocketCount or 0)>0)
    end
    patch(c.displayItemSectionSockets, "height", function() return shown() and 28 or 0 end)
    patch(c.displayItemSocketRune, "shown", shown)
    patch(c.displayItemSocketRune, "label", function() return "^7" .. L("增幅孔", "Sockets") end)
    patch(c.displayItemSocketJewel, "x", 127)
    patch(c.displayItemSocketJewel, "label", function() return "^8" .. L("珠宝", "Jewel") end)
    patch(c.displayItemSocketRuneEdit, "changeFunc", function(buf)
        if not tab.displayItem or buf == "" then return end
        edit(A.resize(build, tab.displayItem, tonumber(buf)))
    end)
    local button=new("ButtonControl"):ButtonControl({"LEFT",c.displayItemSocketJewelEdit,"RIGHT"},{8,0,123,20},
        function()
            local item=tab.displayItem
            if not item then return "" end
            return L("腐化至 ","Corrupt to ")..A.corruptLimit(item)..L(" 孔"," slots")
        end,function() edit(A.corrupt(build,tab.displayItem)) end)
    button.shown=function()
        local item=tab.displayItem
        return shown() and item and A.corruptLimit(item)>0
    end
    button.enabled=function() return A.canCorrupt(tab.displayItem) end
    button.tooltipText=L("模拟腐化增加 1 孔。先补满普通孔，保留已镶嵌的增幅器。保存或添加物品后才生效。",
        "Simulate +1 corruption socket after normal sockets. Save or add the item to commit.")
    patch(c,"zhCorruptSocket",button)
    local info=new("LabelControl"):LabelControl({"LEFT",button,"RIGHT"},{7,0,0,14},function()
        if state.message then return "^xFFD26A"..state.message end
        local item=tab.displayItem
        if not item then return "" end
        return "^8"..L("孔位 ","Slots ")..item.itemSocketCount.."/"..A.capacity(item)
    end)
    info.shown=shown
    patch(c,"zhAugmentInfo",info)
    for i = 1, 6 do
        local drop = c["displayItemRune"..i]
        if i == 1 then patch(drop, "x", 68) end
        patch(drop, "width", 390)
        patch(drop, "droppedWidth", 390)
        patch(c["displayItemRuneLabel"..i], "label", function()
            return "^7" .. L("增幅器 ", "Socket ") .. i
        end)
        patch(drop, "selFunc", function(_, row)
            if tab.displayItem and row then edit(A.change(build, tab.displayItem, i, row.name)) end
        end)
        patch(drop, "tooltipFunc", tooltipFor(tab, i))
    end
    update(tab)
    return true
end

function A.uninstall(build)
    local tab = build and build.itemsTab
    local state = tab and tab.zhCraftAugments
    if state then
        for _, restore in ipairs(state.restore) do restore() end
        tab.zhCraftAugments = nil
        if tab.displayItem then
            local _, byName = indexed(tab, tab.displayItem)
            if not lockReason(tab.displayItem, byName) then tab:UpdateRuneControls() end
        end
    end
end

return A
