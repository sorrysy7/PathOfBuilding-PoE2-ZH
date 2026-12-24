-- Adapters for the 0.28.0 UI. All edits operate on the local module string.
-- Callers verify the original file hashes before loading these adapters.
-- Match literals only. If the expected context changes, fail before evaluation.
local adapters = {}

local function adapt(name, configure)
    local module = name:find("/", 1, true) and name or "Classes/" .. name
    adapters[module] = function(source)
        local function mismatch(anchor)
            error(module .. ": incompatible adapter at " .. anchor:sub(1, 90), 0)
        end
        local function unique(anchor)
            local pos = source:find(anchor, 1, true)
            if not pos or source:find(anchor, pos + 1, true) then mismatch(anchor) end
            return pos
        end
        local function replace(anchor, text, expected)
            local parts, cursor = {}, 1
            for i = 1, expected or 1 do
                local first, last = source:find(anchor, cursor, true)
                if not first then mismatch(anchor) end
                parts[i] = source:sub(cursor, first - 1) .. text
                cursor = last + 1
            end
            if source:find(anchor, cursor, true) then mismatch(anchor) end
            source = table.concat(parts) .. source:sub(cursor)
        end
        -- Keep the second anchor unless it is part of the disabled handler.
        local function span(first, stop, text, includeStop)
            local start, finish = unique(first), unique(stop)
            if finish <= start then mismatch(stop) end
            if includeStop then finish = finish + #stop end
            source = source:sub(1, start - 1) .. (text or "") .. source:sub(finish)
        end
        configure(replace, span)
        return source
    end
end

adapt("ButtonControl", function(replace)
    replace('DrawString(x + width / 2, y + 2 - overSize, "CENTER_X", height - 4 + overSize * 2, "VAR", label)',
            'ZhCN.button(x + width / 2, y + 2 - overSize, height - 4 + overSize * 2, width - 3, label)')
end)

-- Wait until the upstream parser has tried the full multi-line description.
-- A recognised or intentionally empty native entry always takes precedence.
adapt("PassiveTree", function(replace)
    local marker = 'if not list then\n\t\t\t-- Parser had no idea how to read this modifier'
    replace(marker, [[local fallback = modLib.zhPassives and modLib.zhPassives.lines[line]
        if fallback and (not list or extra) then
            list, extra = copyTable(fallback), nil
        end
        ]] .. marker)
end)

adapt("ConfigTab", function(replace)
    -- Only the Glory condition is a one-to-one replacement. Clear the old
    -- key, or saving the new native switch as false could revive it on load.
    local migrate='local legacyText = configSet.input and configSet.input.customMods or ""'
    replace(migrate, [[
        local input = configSet.input
        if input and input.conditionZhGlory20 ~= nil then
            if input.conditionUsedGlorySkillInPast20Sec == nil then
                input.conditionUsedGlorySkillInPast20Sec = input.conditionZhGlory20
            end
            input.conditionZhGlory20 = nil
        end
        ]] .. migrate)
    local init = 'self.modList = modList'
    replace(init, init .. [[
    if modLib.zhPassives and modLib.zhPassives.enabled then
        modList:NewMod("Condition:ZhConditionalGains","FLAG",true,"Config")
    end]])

    replace('local function searchMatch(varData)', [[local function searchMatch(varData)
        if varData.zhGains and not varData.zhGains.enabled then return false end
        local filter = self.controls.search.buf
        if filter == "条件天赋" or filter:lower() == "passive conditions" then
            local state = modLib.zhPassives
            return state and state.match(self,varData) or false
        end]])
    replace('local label = StripEscapes(varData.label or ""):lower()',
            'local label = ZhCN.search(StripEscapes(varData.label or ""), searchStr)')
end)

adapt("EditControl", function(replace)
    -- User input, selections and cursor offsets are measured as typed.
    -- Inactive gem names, hints and prompts still use the translation layer.
    replace('DrawStringWidth(textHeight, self.font, self.buf) + 2, width',
            'ZhCN.originalWidth(textHeight, self.font, self.buf) + 2, width', 2)
    replace('local caretX = DrawStringWidth(', 'local caretX = ZhCN.originalWidth(', 2)
    local inactive = '(-self.controls.scrollBarH.offset, -self.controls.scrollBarV.offset, "LEFT", textHeight, self.font, '
    replace('DrawString' .. inactive .. 'string.rep', 'ZhCN.originalDraw' .. inactive .. 'string.rep')
    replace('DrawString' .. inactive .. 'self.buf)', '(self.gems and DrawString or ZhCN.originalDraw)' .. inactive .. 'self.buf)')
    local prefix = '(textX, textY, "LEFT", textHeight, self.font, '
    for _, pair in ipairs({{"line)", 1}, {"pre)", 3}, {"sel)", 2}, {"post)", 2},
                          {"self.textCol .. string.rep", 2}, {"self.selCol .. string.rep", 1}, {"string.rep", 1}}) do
        replace('DrawString' .. prefix .. pair[1], 'ZhCN.originalDraw' .. prefix .. pair[1], pair[2])
    end
    replace('DrawString(textX + selWidth, textY, "LEFT", textHeight, self.font, ',
            'ZhCN.originalDraw(textX + selWidth, textY, "LEFT", textHeight, self.font, ', 2)
    for _, pair in ipairs({{"pre", 3}, {"sel", 2}, {"post", 1}}) do
        local args = '(textHeight, self.font, ' .. pair[1] .. ')'
        replace('DrawStringWidth' .. args, 'ZhCN.originalWidth' .. args, pair[2])
    end
    replace('if caretChar:match("%w") then', [[if caretChar:byte() and caretChar:byte() >= 128 then
                    self.sel = self.caret
                    self.caret = utf8.next(self.buf,self.caret,1) or #self.buf+1
                elseif caretChar:match("%w") then]])
    replace([[text = text:gsub("[\128-\255]","?")]], "-- Keep UTF-8 for the control's own input filter.")
    local back = 'self.buf = self.buf:sub(1, self.caret - 1 - len) .. self.buf:sub(self.caret)'
    local forward = 'self.buf = self.buf:sub(1, self.caret - 1) .. self.buf:sub(self.caret + len)'
    replace(back, [[while self.caret-len > 1 and self.buf:byte(self.caret-len)>=128 and self.buf:byte(self.caret-len)<192 do len=len+1 end
            ]] .. back)
    replace(forward, [[while self.caret+len <= #self.buf and self.buf:byte(self.caret+len)>=128 and self.buf:byte(self.caret+len)<192 do len=len+1 end
            ]] .. forward)
    local focus = 'function EditClass:OnFocusGained()'
    replace(focus, focus .. [[

    if main.mode == "BUILD" and not main.zhTreeInput and not self.zhPasteHint and ZhCN.active then
        local tab = main.modes.BUILD.treeTab
        if tab and tab.controls.treeSearch == self then
            self.zhPasteHint = true
            table.insert(main.toastMessages, "中文输入提示\n当前环境可用 Ctrl+V 或右键粘贴中文搜索。")
        end
    end]])
end)

adapt("GemSelectControl", function(replace)
    replace([["^ %a':-"]], [["^ %a%d':\128-\255-"]])
    local build = "function GemSelectClass:BuildList(buf)"
    replace(build, build .. "\n\tself.zhGeneration = ZhCN.generation")
    replace('((" "..gemData.name:lower()):match(pattern))', 'ZhCN.gemMatch(gemData.name, pattern)')
    local matches = 'ZhCN.matchesGem(self.gems[gemId].name,self.buf)'
    replace('self.gems[gemId].name:lower() == self.buf:lower()', matches)
    replace('self.buf:lower() == self.gems[gemId].name:lower()', matches)
    local draw = "function GemSelectClass:Draw(viewPort, noTooltip)\n\tlocal enabled = self:IsEnabled()"
    replace(draw, draw .. "\n" .. [=[
	if self.dropped and self.zhGeneration ~= ZhCN.generation then
		self:BuildList(self.searchStr or "")
		self:SyncSelection()
	end]=])
end)

adapt("PassiveTreeView", function(replace)
    replace('if self.searchStrCached ~= self.searchStr then',
            'if self.searchStrCached ~= self.searchStr or self.zhGeneration ~= ZhCN.generation then\n\t\tself.zhGeneration = ZhCN.generation')
    -- Normalize common IME punctuation only for matching. Keep the exact
    -- edit buffer and support the original Lua pattern syntax.
    replace("search = search:lower()", [[search = search:lower():gsub("　"," "):gsub("％","%%")]])
    -- Preserve the native oil: syntax. For the 1.0 editor, match the
    -- displayed ingredient name as well as the English short name.
    replace("local searchWords = {}", [[search = search:gsub("^涂油：", "oil: "):gsub("^涂油:", "oil: ")
                :gsub("^oil:%s*", "oil: ")
            local searchWords = {}]])
    replace('PCall(search, recipeName:gsub("Oil",""):lower(), needMatches)',
            'PCall(search, recipeName:gsub("Oil",""):lower(), needMatches, self.zhOilNames and self.zhOilNames[recipeName])')
    replace("return searchWords", [[for i,term in ipairs(searchWords) do
                if term:match("%d%%$") then searchWords[i] = term .. "%" end
            end
            return searchWords]])
    replace('local function search(haystack, need)', [[local bilingual = self.searchStr:find("[\128-\255]") and self.searchStr:find("%a")
    local function search(haystack, need, english)]])
    replace('if haystack:matchOrPattern(need[i]) then',
            'if haystack:matchOrPattern(need[i]) or english and english:matchOrPattern(need[i]) then')
    for _, field in ipairs({"node.dn", "line", "node.type", "node.unlockConstraint.ascendancy"}) do
        replace("PCall(search, " .. field .. ":lower(), needMatches)",
                "PCall(search, ZhCN.search(" .. field .. ", self.searchStr), needMatches, bilingual and " .. field .. ":lower())")
    end
end)

adapt("ItemDBControl", function(replace)
    replace('local ItemDBClass = newClass("ItemDBControl", "ListControl")', [[
local ItemDBClass = newClass("ItemDBControl", "ListControl")
local weaponRules = LoadModule("Adapter/WeaponRules")]])
    -- "Weapon 2" normally contains shields and quivers only. Include actual
    -- off-hand weapons when ranking for this hand, subject to the checks below.
    replace('local primarySlot = item:GetPrimarySlot()', [[local primarySlot = item:GetPrimarySlot()
        if (primarySlot == "Weapon 1" or primarySlot == "Focus") and self.slotList[self.controls.slot.selIndex] == "Weapon 2"
                and weaponRules.filtering(self) then primarySlot = "Weapon 2" end]])
    replace('function ItemDBClass:ListBuilder()', [[function ItemDBClass:ListBuilder()
    local checkWeapons = weaponRules.filtering(self)
    local excluded = 0
    local checkedAt = GetTime()
    self.zhHands = {}]])
    replace('t_insert(list, item)', [[local hands
            if checkWeapons and weaponRules.handItem(item) then
                hands = weaponRules.hands(self,item)
                self.zhHands[item] = hands
                if GetTime() - checkedAt > 50 then
                    self.defaultText = ZhCN.active and "^7正在检查武器类型…" or "^7Checking weapons..."
                    coroutine.yield()
                    checkedAt = GetTime()
                end
            end
            if not hands or next(hands) then
                t_insert(list, item)
            else
                excluded = excluded + 1
            end]])
    replace('if self.itemsTab:IsItemValidForSlot(item, slotName) and not slot.inactive',
            [[if (not self.zhHands[item] or self.zhHands[item][baseWeaponSlotName(slotName)])
                    and self.itemsTab:IsItemValidForSlot(item, slotName) and not slot.inactive]])
    -- Ctrl-click normally equips a weapon in the main hand, even for a
    -- recommendation evaluated only in the off hand. Keep Ctrl+Shift when legal.
    local primary = 'local slotName = newItem:GetPrimarySlot()'
    replace(primary, primary .. [[

        local hands = self.zhHands and self.zhHands[item]
        if hands and slotName == "Focus" then slotName = "Weapon 2" end]])
    local equip = 'self.itemsTab.slots[slotName]:SetSelItemId(newItem.id)'
    replace(equip, [[if hands then
                local hand = IsKeyDown("SHIFT") and "Weapon 2" or "Weapon 1"
                local env = self.itemsTab.build.calcsTab.mainEnv
                slotName = weaponSetSlotName(hands[hand] and hand or next(hands), env and env.weaponSet or self.itemsTab.activeItemSet.weaponSet)
            end
            ]] .. equip)
    local noMatch = 'self.defaultText = "^7No items found that match those filters."'
    replace(noMatch, noMatch .. [[

    if #list == 0 and excluded > 0 then
        local hint = weaponRules.skillHint(self.itemsTab.build)
        self.defaultText = "^7" .. (hint and hint .. "\n" or "") .. (ZhCN.active
            and "所选栏位没有适用的传奇武器。\n按名称排序并选不限需求可浏览武器库。"
            or "No compatible unique weapon for this slot.\nBrowse by name with any requirements.")
    end]])
    replace('return colorCodes[item.rarity] .. item.name', [[
        if self.dbType == "UNIQUE" and weaponRules.handItem(item) then
            return "^8[" .. weaponRules.label(item,self.zhHands and self.zhHands[item]) .. "]  " .. colorCodes[item.rarity] .. item.name
        end
        return colorCodes[item.rarity] .. item.name]])
    for _, field in ipairs({"item.name", "line.line", "mod.name"}) do
        replace("PCall(string.matchOrPattern, " .. field .. ":lower(), searchStr)",
                "PCall(string.matchOrPattern, ZhCN.search(" .. field .. ", searchStr), searchStr)",
                field == "line.line" and 4 or 1)
    end
    replace('if self.itemsTab.build.outputRevision ~= self.listOutputRevision then',
            'if self.itemsTab.build.outputRevision ~= self.listOutputRevision or self.zhGeneration ~= ZhCN.generation then\n\t\tself.zhGeneration = ZhCN.generation')
end)

adapt("Tooltip", function(replace)
    replace("local doUpdate = false", [[local doUpdate = self.showChinese ~= ZhCN.active or self.zhGeneration ~= ZhCN.generation
	self.zhGeneration = ZhCN.generation
	self.showChinese = ZhCN.active]])
    local addLine = "function TooltipClass:AddLine(size, text, font, background, modLine)"
    replace(addLine, addLine .. "\n" .. [[    if ZhCN.active and type(text) == "string" and text:find("\n", 1, true) then
        text = ZhCN.translate(text)
    end]])
end)

adapt("PartyTab", function(replace)
    -- Avoid a tab-only line in the wrapped tooltip text.
    replace("\n\t\n\tAll of these effects can be found", "\n\n\tAll of these effects can be found")
    replace("if width ~= self.controls.notesDesc.lastWidth then",
            [[if width ~= self.controls.notesDesc.lastWidth or self.controls.notesDesc.zh ~= ZhCN.active or self.controls.notesDesc.zhGeneration ~= ZhCN.generation then
            self.controls.notesDesc.zhGeneration = ZhCN.generation
            self.controls.notesDesc.zh = ZhCN.active]])
end)

-- The localized edition has no account client. Replace the module before it
-- executes, and remove online account and trade dispatch from the UI.
adapters["Classes/PoEAPI"] = [[
local PoEAPIClass = newClass("PoEAPI")
function PoEAPIClass:PoEAPI()
	self.ERROR_NO_AUTH = "Sign-in disabled"
	return self
end
function PoEAPIClass:ValidateAuth(callback)
	callback(false, false)
end
function PoEAPIClass:FetchAuthToken(callback)
	callback(nil, self.ERROR_NO_AUTH, false)
end
function PoEAPIClass:DownloadCharacterList(realm, callback)
	callback(nil, self.ERROR_NO_AUTH, false)
end
function PoEAPIClass:DownloadCharacter(realm, name, callback)
	callback(nil, self.ERROR_NO_AUTH, false)
end
]]

-- Carry a one-shot snapshot through Init. Never stash it on the shared build
-- object: a failed/cancelled import must not affect the next build.
adapt("Modules/Build", function(replace)
    replace("function buildMode:Init(dbFileName, buildName, buildXML, convertBuild, importLink)",
            "function buildMode:Init(dbFileName, buildName, buildXML, convertBuild, importLink, zhQuestRewards)")
    local sidebar="function buildMode:AddDisplayStatList(statList, actor, actorName)"
    replace(sidebar,sidebar..[[
    if actor.output.SquireActive and modLib.zhSquireStats then
        statList=modLib.zhSquireStats(self,statList,actor.output) or statList
    end
    ]])
    local compare="function buildMode:CompareStatList(tooltip, statList, actor, baseOutput, compareOutput, header, nodeCount)"
    replace(compare,compare..[[
    if baseOutput.SquireActive and modLib.zhSquireStats then
        statList=modLib.zhSquireStats(self,statList,baseOutput,compareOutput) or statList
    end
    ]])
    local disabled="if self.calcsTab.mainEnv.player.mainSkill.activeEffect.statSet.skillFlags.disable then"
    replace(disabled,"if not self.calcsTab.mainOutput.SquireActive and self.calcsTab.mainEnv.player.mainSkill.activeEffect.statSet.skillFlags.disable then")
    local warnings="self:InsertItemWarnings()"
    replace(warnings,warnings..[[
    local notice=modLib.zhMeleeWarning and modLib.zhMeleeWarning(self)
    if notice then InsertIfNew(self.controls.warnings.lines,notice) end
    ]])
    local output = "-- Build calculation output tables"
    replace(output, [[LoadModule("Adapter/CalcFixes/ImportRewards").restore(self, zhQuestRewards)
    ]] .. output)
end)

adapt("ImportTab", function(replace, span)
    local ctor = "function ImportTabClass:ImportTab(build)"
    replace(ctor, 'local zhImport = LoadModule("Adapter/CalcFixes/ImportRewards")\n' .. ctor)
    replace(':PoEAPI(main.lastToken, main.lastRefreshToken, main.tokenExpiry)', ':PoEAPI()')
    span('return "^7Character import status:', 'self.controls.characterImportAnchor = new(',
        [[return "^7" .. zhImport.instructions()
	end)

	]])
    span('-- Stage: Authenticate', 'self.controls.authenticateButton.shown = function()', [[self.controls.authenticateButton = new("ButtonControl"):ButtonControl({ "TOPLEFT", self.controls.characterImportAnchor, "TOPLEFT" }, { 0, 0, 200, 16 }, function()
		return ZhCN.active and "本版未启用账号登录" or "Account sign-in disabled"
	end)
	self.controls.authenticateButton.enabled = false
	]])
    span('function ImportTabClass:RefreshAuthStatus()', 'function ImportTabClass:Load(xml, fileName)', [[function ImportTabClass:RefreshAuthStatus()
	self.charImportMode = "AUTHENTICATION"
	self.charImportStatus = colorCodes.WARNING .. (ZhCN.active and "本版未启用账号登录" or "Sign-in disabled")
end

]])
    replace('function(body, errMsg, updateSettings)', 'function(body, errMsg)', 2)
    replace('\t\tif updateSettings then\n\t\t\tself:SaveApiSettings()\n\t\tend\n', '', 2)
    for tabs=3,4 do
        replace('self.charImportMode = "AUTHENTICATION"\n' .. string.rep('\t',tabs)
            .. 'self.charImportStatus = colorCodes.WARNING.."Not authenticated"', 'self:RefreshAuthStatus()')
    end
    replace('self.charImportStatus = colorCodes.WARNING.."Not authenticated"', 'self:RefreshAuthStatus()')
    local ready = "self.controls.poe2ExportDesc2 = new("
    replace(ready, "zhImport.attach(self, importCodeHandle, importSelectedBuild)\n\t" .. ready)
    replace("return (self.build.dbFileName or self.controls.importCodeMode.selIndex == 3) and self.importCodeValid",
            "return not self.importCodeFetching and (self.build.dbFileName or self.controls.importCodeMode.selIndex == 3) and self.importCodeValid")
    replace("self.importCodeJson = nil", "self.importCodeJson = nil\n        zhImport.reset(self)")
    local input = "for j=1,#buildSites.websiteList do"
    replace(input, [[if zhImport.route(self, urlText) then return end
        if zhImport.needsCode(urlText) then
            self.importCodeDetail = colorCodes.WARNING .. zhImport.codeHint()
            return
        end
        ]] .. input)
    -- The BUILD singleton can now represent a different character. Discard
    -- stale results rather than applying their data to the new active build.
    local fetch = "if self.importCodeSite and not self.importCodeXML then"
    replace("if not xmlText then", "if not xmlText or not zhImport.valid(self, xmlText) then")
    replace(fetch, "if self.importCodeFetching or zhImport.action(self) then return end\n\t\t" .. fetch)
    local download = "buildSites.DownloadBuild(self.controls.importCodeIn.buf, selectedWebsite, function(isSuccess, data)"
    replace(download, [[local requested, revision = self.controls.importCodeIn.buf, self.zhImportRevision
            buildSites.DownloadBuild(requested, selectedWebsite, function(isSuccess, data)
                if self.build.importTab ~= self or not self.build.savers or self.zhImportRevision ~= revision or self.controls.importCodeIn.buf ~= requested then
                    self.importCodeFetching = false
                    return
                end]])
    replace('colorCodes.WARNING.."Warning:^7 Importing to the current build will erase ALL existing data for this build."',
            'zhImport.warning(self)')
    replace('self.build:Shutdown()\n\t\t\t\tself.build:Init(self.build.dbFileName, self.build.buildName, self.importCodeXML, false, self.importCodeSite and self.controls.importCodeIn.buf or nil)',
            'if not zhImport.load(self, self.build.dbFileName, self.build.buildName) then return end')
    replace('self.build:Shutdown()\n\t\t\tself.build:Init(false, "Imported build", self.importCodeXML, false, self.importCodeSite and self.controls.importCodeIn.buf or nil)\n\t\t\tself.build.viewMode = "TREE"',
            'zhImport.openNew(self)')
    -- Quest rewards are passive nodes as of 0.27. Boss progression is still
    -- imported independently via ImportQuestRewardConfig.
    local quest = "function ImportTabClass:ImportQuestRewardConfig(questStats)"
    replace(quest, quest .. "\n    if not questStats then return end")
    local import = "function ImportTabClass:ImportPassiveTreeAndJewels(charData)"
    replace(import, import .. "\n    local rewards = zhImport.selected(self) and zhImport.snapshot(self.build.spec)")
    local undo = "self.build.spec:AddUndoState()\n\tself:ImportQuestRewardConfig(charPassiveData.quest_stats)"
    replace(undo, "if rewards then zhImport.restore(self.build, rewards, true) end\n\t"..undo)
end)

adapt("TradeQuery", function(_, span)
    span('function TradeQueryClass:FormatOAuthLoginStatus(', '---@param itemsTab ItemsTab')
    span('if not main.api then', '-- set\n\tself.hostName')
    span('-- Method to pull down and interpret available leagues', '--- @param currencyId string', [[function TradeQueryClass:PullLeagueList()
    self.itemsTab.leagueDropList = { "Standard", "Hardcore" }
    self.controls.league:SetList(self.itemsTab.leagueDropList)
    self.controls.league.selIndex = 1
    self.pbLeague = "Standard"
end

]])
    span('local generalCurrencies = {', 'local function initStatSortSelectionList(list)', [[function TradeQueryClass:PullCXData()
end

]])
    span('self.loginStatus = function()', '-- Buyout selection', [[self.controls.poesessidButton = new("ButtonControl"):ButtonControl({ "TOPLEFT", self.controls.setSelect, "TOPLEFT" }, { 0, row_height + row_vertical_padding, 188, row_height }, function()
		return ZhCN.active and "本版未启用账号登录" or "Account sign-in disabled"
	end)
	self.controls.poesessidButton.enabled = false
	self.controls.poesessidButton.tooltipText = function()
		return ZhCN.active and "可生成交易网站的搜索链接，请在浏览器中查看。" or "Generate a trade search link and open it in your browser."
	end

	]])
    span('self.controls.authenticateButton = new(', 'self.controls.sectionAnchor = new(')
    span('local function getSelectedSlot()', 'local nameColor = slotTbl.unique')
    span('if main.api.authToken == nil then', 'self.tradeQueryGenerator:RequestQuery(activeSlot,', [[local url = self.tradeQueryRequests:buildUrl(self.hostName .. "trade2/search", self.pbRealm, self.pbLeague)
			url = url .. "/" .. tradeHelpers.B64GzipEncode(dkjson.encode(query))
			controls["uri"..context.row_idx]:SetText(url, true)
		end
		]])
    span('controls["bestButton"..row_idx].tooltipText =', 'controls["bestButton" .. row_idx].onHover =',
         'controls["bestButton"..row_idx].tooltipText = self.controls.poesessidButton.tooltipText\n\t')
    span('controls["priceButton" .. row_idx] = new(', 'local clampItemIndex = function(index)', [[controls["priceButton" .. row_idx] = new("ButtonControl"):ButtonControl({ "TOPLEFT", controls["uri" .. row_idx], "TOPRIGHT" }, { 8, 0, 100, row_height }, "Price Item")
	controls["priceButton"..row_idx].enabled = false
	controls["priceButton"..row_idx].tooltipText = self.controls.poesessidButton.tooltipText
	]])
    span('-- perform a generic search to make sure the authorization is valid.',
         'self:SetNotice(self.controls.pbNotice, "Error: " .. tostring(errMsg))\n\t\tend\n\tend)\nend', 'end', true)
end)

adapt("TradeQueryGenerator", function(_, span)
    span('ConPrintf("Regenerating QueryMods.lua")', 'function TradeQueryGeneratorClass:BuildModData(queryModFilePath)',
         'self.modData = {}\nend\n\n')
end)

adapt("TradeQueryRequests", function(_, span)
    span('---Main routine for processing request queue', '---Performs search and fetches results\n',
        [[function TradeQueryRequestsClass:ProcessQueue()
	for _, queue in pairs(self.requestQueue) do
		while #queue > 0 do
			local request = table.remove(queue, 1)
			request.callback(nil, "Account sign-in disabled", unpack(request.callbackParams or {}))
		end
	end
end

]])
    span('function TradeQueryRequestsClass:FetchLeagues(realm, callback)', '--- Build search and trade URLs', [[function TradeQueryRequestsClass:FetchLeagues(realm, callback)
    callback({ "Standard", "Hardcore" }, nil)
end

]])
end)

-- A conditional passive can itself connect its prerequisites. In 0.28.0
-- registering refund dependencies before checking reachability disconnects
-- the whole branch when the player refunds the longer route around it.
adapt("PassiveSpec", function(replace)
    local start="function PassiveSpecClass:BuildAllDependsAndPaths()"
    replace(start,start..[[
    local planner = modLib and modLib.zhTree
    local active = planner and planner.enabled and self.treeVersion == "1_0"
    if active then planner.validate(self) end
    ]])
    local early="if node.unlockConstraint then\n\t\t\tfor _, nodeId in ipairs(node.unlockConstraint.nodes) do\n\t\t\t\tif self.nodes[nodeId] then\n\t\t\t\t\tt_insert(self.nodes[nodeId].depends, node)"
    replace(early, "if not active and "..early:sub(4))
    local done="-- All other dependencies resolved"
    replace(done, "if active then if planner.validate(self) then return self:BuildAllDependsAndPaths() end planner.dependencies(self) end\n\t"..done)
    local alloc="function PassiveSpecClass:AllocNode(node, altPath)"
    replace(alloc,alloc..[[
    local planner = modLib and modLib.zhTree
    if planner and planner.enabled and planner.lock(self,node,self.allocMode) then return end
    ]])
    -- Native AllocNode now handles exclusive weapon mastery choices. The
    -- per-set counters still run outside CountAllocNodes' isFreeAllocate guard.
    local count="if node.allocMode == 1 then"
    replace(count,[[
        if modLib and modLib.zhTree and modLib.zhTree.enabled and node.isFreeAllocate then
            -- Do not spend weapon points on a free mastery or a quest reward.
        else]]..count)
    local path="-- Allocate all nodes along the path"
    replace(path,[[
    if planner and planner.enabled then
        for _, step in ipairs(path) do
            if planner.lock(self,step,self.allocMode) then return end
        end
    end
    ]]..path)
end)

adapt("CalcsTab", function(replace)
    local output="function CalcsTabClass:BuildOutput(validateWeaponSets)"
    replace(output,output..[[
    if modLib.zhResolveSquire then modLib.zhResolveSquire(self.build) end
    ]])
    local dps="local modifiedDps = modified.CombinedDPS + (modified.Minion and modified.Minion.CombinedDPS or 0)"
    replace(dps,[[
    if modified.SquireActive or original.SquireActive then
        if not (modified.SquireDPS and original.SquireDPS) or modified.SquireDPS<=0 then return 0,defence end
        return original.SquireDPS/modified.SquireDPS-1,defence
    end
    ]]..dps)
    local block="if not hiddenByLockedAscendancyNode then"
    replace(block,[[
            local planner=modLib and modLib.zhTree
            if planner and planner.enabled and not planner.reportable(self.build,node) then
                hiddenByLockedAscendancyNode=true
            end
            ]]..block)
end)

adapt("TreeTab", function(replace)
    local draw="function TreeTabClass:Draw(viewPort, inputEvents)"
    replace(draw,draw..[[
    local planner=modLib and modLib.zhTree
    local top=0
    if planner and planner.enabled and self.build.spec.treeVersion=="1_0" then
        top=planner:toolbar(self,viewPort)
    end
    ]])
    local paint="self:DrawControls(viewPort)"
    replace(paint,[[
    if top>0 then
        SetDrawColor(0.048,0.055,0.067,1)
        DrawImage(nil,viewPort.x,viewPort.y,viewPort.width,top)
        SetDrawColor(0.32,0.29,0.24,1)
        DrawImage(nil,viewPort.x,viewPort.y+top-1,viewPort.width,1)
        SetDrawColor(1,1,1,1)
    end
    ]]..paint)
    local jump="if self.jumpToNode then"
    replace(jump,[[
    treeViewPort.y=treeViewPort.y+top
    treeViewPort.height=math.max(treeViewPort.height-top,1)
    ]]..jump)
    local report="function TreeTabClass:IsPowerReportNode(node)"
    replace(report,report..[[
    local planner=modLib and modLib.zhTree
    if planner and planner.enabled and not planner.reportable(self.build,node) then return false end
    ]])
end)

-- Resolve the transforms after the signed loader has taken over. The 1.7
-- launcher precompiles Classes.lua before it installs the module dispatch.
local translatedView = adapters["Classes/PassiveTreeView"]
adapters["Classes/PassiveTreeView"] = function(source)
    local body=translatedView(source)
    return ("local body=%q\n"):format(body)..[[
        body=LoadModule("Adapter/CalcFixes/HiddenView")(body)
        local wt=LoadModule("Adapter/CalcFixes/WeaponTrees")
        body=wt.transform(body)
        return assert(loadstring(body,"@Classes/PassiveTreeView.lua"))()
    ]]
end

return adapters
