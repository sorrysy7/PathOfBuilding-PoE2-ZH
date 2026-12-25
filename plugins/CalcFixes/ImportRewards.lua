-- The 1.7 host loads this UI adapter even with calculation fixes disabled.
local sync = LoadModule("Adapter/CalcFixes/SyncMain")
local squire = LoadModule("Adapter/CalcFixes/SquireImport")
local M = {}
local function L(zh, en)
    return ZhCN.active and zh or en
end

function M.reset(tab)
    tab.zhCharacter=nil
    sync.reset(tab)
end

-- JSON is local input only. Do not pass a credential-bearing object to URL
-- handlers, enable development mode or invoke the unconfirmed native path.
function M.route(tab,text)
    if text:sub(1,1)~="{" then return sync.route(tab,text) end
    local char,reason=squire.decode(text)
    tab.zhCharacter=char
    tab.importCodeValid=char~=nil
    if char then
        tab.importCodeDetail=colorCodes.POSITIVE..(char.squire and #char.squire>0
            and L("本地角色 JSON · 侍从装备 ","Local JSON · Squire items ")..#char.squire
            or L("本地角色 JSON · 无侍从装备","Local JSON · no Squire gear"))
    elseif reason=="private" then
        tab.controls.importCodeIn:SetText("",false)
        tab.importCodeDetail=colorCodes.NEGATIVE..L("请移除令牌、密码或 Cookie","Remove credentials or cookies")
    else
        tab.importCodeDetail=colorCodes.NEGATIVE..L("需完整的角色 JSON","Invalid character JSON")
    end
    return true
end

function M.action(tab)
    -- The local XML picker updates the tab without running the text callback.
    if tab.zhSource or tab.importCodeXML then tab.zhCharacter=nil end
    if not tab.zhCharacter then return sync.action(tab) end
    if tab.zhCharacter.squire and #tab.zhCharacter.squire>0 and not main.pluginManager:enabled("squire-dps") then
        main:OpenMessagePopup(L("角色 JSON","Character JSON"),
            L("此角色带有侍从装备，请先在 F8 启用侍从插件。","Enable the Squire plugin in F8 before importing this gear."))
        return true
    end
    if tab.controls.importCodeMode.selIndex==3 then
        main:OpenMessagePopup(L("角色 JSON","Character JSON"),
            L("请先导入为新流派，生成流派码后再对比。","Import as new and generate a code before comparing."))
    else
        tab.zhApply()
    end
    return true
end

function M.instructions()
    if sync.enabled() then
        return L("选择角色来源，或粘贴流派码、分享链接或角色 JSON。请勿粘贴登录凭据。",
                 "Paste a build code, share link or character JSON. Never paste credentials.")
    end
    return L("国服：复制 WeGame 角色分享链接，在编年史转成 PoB Code，再粘贴到下方。",
             "China realm: convert a WeGame character link on PoE2DB, then paste the PoB Code below.")
end

function M.needsCode(text)
    local url = text:lower()
    return url:match("^https?://www%.wegame%.com%.cn/helper/poe2/")
        or url:match("^https?://wegame%.com%.cn/helper/poe2/")
        or url:match("^https?://poe2db%.tw/[%w%-_]+/qq_build%?")
end

function M.codeHint()
    return L("请先在编年史复制 PoB Code", "Copy the PoB Code from PoE2DB first")
end

function M.valid(tab, xml)
    if sync.parse(xml) then return true end
    tab.importCodeDetail = colorCodes.NEGATIVE .. L("流派数据损坏或版本不兼容", "Invalid or incompatible build")
    return false
end

function M.selected(tab)
    local c = tab.controls
    return c.keepQuestRewards and c.keepQuestRewards.state and c.importCodeMode.selIndex ~= 3
end

local function warning(tab)
    if sync.partial(tab) then
        return colorCodes.WARNING .. L("仅更新角色：替换等级、天赋、装备和技能。^7\n保留当前配置、任务奖励和笔记。请确认是同一个角色。",
            "Replace level, trees, items and skills.^7\nKeep configurations, quest rewards and notes. Check the character first.")
    end
    if M.selected(tab) then
        return colorCodes.WARNING .. L("将当前天赋树的任务奖励带入导入后的活动天赋树。^7\n导入将覆盖当前流派的其他内容，建议先另存副本。",
            "Copy quest rewards from the current tree to the incoming active tree.^7\nOther build data will be replaced. Save a copy first.")
    end
    return colorCodes.WARNING .. L("导入将覆盖当前流派的全部内容，包括任务奖励。",
        "Warning:^7 Importing to the current build will erase ALL existing data for this build.")
end

local function keeping(tab)
    local c=tab.controls
    return c.keepSquire and c.keepSquire.state and c.importCodeMode.selIndex~=3 and squire.canKeep(tab.build)
end

function M.warning(tab)
    local text=warning(tab)
    if keeping(tab) then
        return text.."\n"..L("来源未提供侍从装备时，保留当前侍从实装。","Keep local Squire gear if absent from the source.")
    end
    return text
end

-- Only the preference for replacing the current build persists. New builds
-- require explicit opt-in each time; comparison builds always stay intact.
local function help(c, target, topic, zh, en, offset)
    local b = new("ButtonControl"):ButtonControl({"LEFT", c[target], "RIGHT"},
        {offset or 6, 0, 20, 20}, "^xECD499?", function() main.pluginManager:open("import-help",topic) end)
    b.tooltipText = function() return L(zh.." · 查看图解",en.." · Show guide") end
    b.shown = function() return main.pluginManager and main.pluginManager:enabled("import-help") end
    c[target.."Help"] = b
end

function M.attach(tab, readCode, apply)
    local c = tab.controls
    sync.attach(tab, readCode, apply)
    squire.attach(tab)
    c.cnConverter = new("ButtonControl"):ButtonControl(
        {"TOPLEFT", c.characterImportAnchor, "TOPLEFT"}, {function() return sync.enabled() and 408 or 0 end, -3, 194, 20},
        function() return L("国服  编年史转码", "WeGame to PoB (PoE2DB)") end,
        function() OpenURL("https://poe2db.tw/cn/account") end)
    c.cnConverter.tooltipText = function()
        return L("打开第三方网站，仅提交愿意公开的角色分享链接。\n在 WeGame 中选择角色，点一键分享并复制链接。\n在编年史粘贴并提交，复制 PoB Code。无需提供密码或登录凭证。",
            "Opens a third-party site. Only submit a link you want to share publicly.\nUse Share in WeGame, paste the character link on PoE2DB and copy the PoB Code.\nNever submit passwords or login tokens.")
    end
    local mode = c.importCodeMode
    if not tab.build.dbFileName then mode.selIndex = 2 end
    local path = main.userPath .. "PoB2-keep-quest-rewards.txt"
    local f = io.open(path, "rb")
    local byMode = { f and f:read(4) == "on" or false, false, false }
    if f then f:close() end
    local function label()
        return L("保留当前任务奖励", "Keep current quest rewards")
    end
    local function tooltip()
        if mode.selIndex == 3 then
            return L("对比流派始终使用自身的任务奖励。", "Comparisons always use their own rewards.")
        end
        return L("将当前天赋树的任务奖励（含精魂、属性和可选奖励）带入导入后的活动天赋树。\n覆盖当前流派时记住勾选状态。导入为新流派时需单独勾选。\n其他配置、天赋和装备仍按导入内容处理。",
            "Copy only the active tree's quest reward nodes and choices to the incoming active tree.\nRemember this setting for replacements. New builds require explicit opt-in.\nOther settings, passives and gear follow the imported build.")
    end
    local keep = new("CheckBoxControl"):CheckBoxControl(
        {"LEFT", c.importCodeGo, "RIGHT"}, {14, 0, 18}, label(),
        function(state)
            local index = mode.selIndex
            if index == 3 then return end
            byMode[index] = state
            if index ~= 1 then return end
            local pref = io.open(path, "wb")
            if pref then
                local ok = pref:write(state and "on" or "off")
                if pref:close() and ok then return end
            end
            main:OpenMessagePopup(L("任务奖励", "Quest rewards"),
                L("当前选择仍生效，但无法保存此偏好。", "Selection applied, but the preference could not be saved."))
        end, tooltip, byMode[mode.selIndex])
    keep.labelRight = true
    keep.label = function()
        local text = label()
        keep.labelWidth = DrawStringWidth(14, "VAR", text) + 5
        return text
    end
    keep.enabled = function() return mode.selIndex ~= 3 and not tab.importCodeFetching and not sync.partial(tab) end
    c.keepQuestRewards = keep
    local gear = new("CheckBoxControl"):CheckBoxControl(
        {"TOPLEFT",mode,"BOTTOMLEFT"},{0,function() return sync.enabled() and 32 or 7 end,18},
        L("保留当前侍从实装","Keep current Squire gear"),nil,
        function() return L("同一角色再次导入时，若来源未带侍从装备，复制当前流派已应用的实装与战斗设置。\n来源有独立方案时优先使用来源。示例、失效引用和空位不会带入。仅本次生效。",
            "Only for the same character. Use the local applied gear and conditions if absent from the source.\nIncoming plans take priority. Examples and missing gear are excluded. This import only.") end,false)
    gear.labelRight=true
    gear.label=function()
        local text=L("保留当前侍从实装","Keep current Squire gear")
        gear.labelWidth=DrawStringWidth(14,"VAR",text)+5
        return text
    end
    gear.shown=function() return main.pluginManager and main.pluginManager:enabled("squire-dps") end
    gear.enabled=function() return mode.selIndex~=3 and not tab.importCodeFetching and squire.canKeep(tab.build) end
    c.keepSquire=gear
    c.squireHint=new("LabelControl"):LabelControl({"LEFT",gear,"RIGHT"},
        {function() return gear.labelWidth+14 end,0,0,14},function()
            if not squire.canKeep(tab.build) then
                return "^8"..L("先在 F6 应用自己的侍从装备。","Apply actual gear in F6 first.")
            end
            return "^8"..L("仅同一角色且来源缺少侍从装备时勾选。","Only for the same character with missing gear.")
        end)
    c.squireHint.shown=gear.shown
    c.sectionBuild.height=function()
        return 182+(sync.enabled() and 25 or 0)+(gear.shown() and 25 or 0)
    end
    local function refresh()
        keep.state = sync.partial(tab) or byMode[mode.selIndex]
    end
    mode.selFunc = function(index)
        gear.state=false
        if index~=1 then c.syncOnly.state=false end
        refresh()
    end
    c.syncOnly.changeFunc=refresh
    help(c,"authenticateButton","local","读取本地存档","Local saves")
    help(c,"ninjaProfile","ninja","国际服角色","poe.ninja")
    help(c,"cnConverter","cn","国服角色","WeGame")
    help(c,"generateCodeByLink","share","分享流派","Share builds")
    help(c,"importCodeHeader","import","导入流派","Import builds")
    help(c,"keepQuestRewards","keep","保留任务奖励","Quest rewards",function() return keep.labelWidth+8 end)
    help(c,"syncOnly","keep","仅更新角色","Character only",function() return c.syncOnly.labelWidth+8 end)
    help(c,"poe2ExportDesc","game","导出到游戏","In-game planner")
end

-- Keep only IDs and choices across a build shutdown.
-- All stats, including Spirit, must come from the current engine's nodes.
function M.snapshot(spec)
    local result = {}
    for id,node in pairs(spec.allocNodes) do
        if node.isQuestReward then
            local override=spec.hashOverrides[id]
            result[id]={effect=override and override.variantEffectId}
        end
    end
    return result
end

-- 0.26 saved *differences* from enabled defaults for fixed rewards and
-- "None" for choices. Migrate only if a real legacy field identifies the
-- old format. No reliable equivalent exists for Seven Pillars in 0.28.
local legacy={
    ["questAct 1ClearfellBeira"]={34570},
    ["questAct 1FreythornKing In The Mists"]={46213},
    ["questAct 1Ogham ManorCandlemass"]={17386},
    ["questAct 2Spires of DesharSisters of Garukhan Shrine"]={49308},
    ["questAct 3Azak BogIgnagduk"]={14354},
    ["questAct 3Jiquani's MachinariumBlackjaw"]={49123},
    ["questAct 4Eye of HinekoraSilent Hall"]={9654},
    ["questInterlude 2Khari CrossingMolten Shrine"]={48343},
    ["questInterlude 3Kriar VillageLythara"]={55625},
    ["questAct 2Valley of the TitansMedallion"]={22820,{
        ["30% increased Charm Charges Gained"]=59392,["30% increased Charm Effect Duration"]=53229}},
    ["questAct 3Venom CryptsVenom Draught"]={52660,{
        ["25% increased Stun Threshold"]=51539,["30% increased Elemental Ailment Threshold"]=1322,
        ["25% increased Mana Regeneration Rate"]=23584}},
    ["questAct 4Eye of HinekoraTribal Medicine"]={61963,{
        ["30% increased Global Armour, Evasion and Energy Shield"]=53541,
        ["+15% of Armour also applies to Elemental Damage"]=28333}},
    ["questAct 4Halls Of The DeadTawhoa's Test"]={30762,{
        ["+5 to Dexterity"]=27836,["+5% to Lightning Resistance"]=24890}},
    ["questAct 4Halls Of The DeadTasalio's Test"]={61559,{
        ["+5 to Intelligence"]=29191,["+5% to Cold Resistance"]=37405}},
    ["questAct 4Halls Of The DeadNgamahu's Test"]={7855,{
        ["+5 to Strength"]=28411,["+5% to Fire Resistance"]=47471}},
    ["questAct 4Abandoned PrisonGoddess of Justice"]={64768,{
        ["30% increased Life Recovery from Flasks"]=37114,["30% increased Mana Recovery from Flasks"]=57480}},
}

local function legacyRewards(input)
    local old=false
    for key in pairs(legacy) do
        if input[key]~=nil then old=true break end
    end
    if not old then return end
    local converted={}
    for key,row in pairs(legacy) do
        local value=input[key]
        local id,options=row[1],row[2]
        if not options and (value==nil or value==true) then
            converted[id]={}
        elseif options and type(value)=="string" then
            local effect=options[value:match("^[^\r\n]+")]
            if effect then converted[id]={effect=effect} end
        end
    end
    return converted
end

local function legacyByTree(build)
    local cfg=build.configTab
    local byConfig,byTree,used={},{},{}
    for id,set in pairs(cfg.configSets) do byConfig[id]=legacyRewards(set.input) end
    if not next(byConfig) then return byTree end

    -- A native selection anywhere identifies a modern build. Even an empty
    -- tree in that build may have been deliberately cleared.
    local native=false
    for _,spec in ipairs(build.treeTab.specList) do
        if next(M.snapshot(spec)) then native=true break end
    end
    if not native then
        for _,spec in ipairs(build.treeTab.specList) do
            local id=cfg.activeConfigSetId
            -- In 0.26 one configuration applied to all trees unless the
            -- user selected a different loadout. Respect linked sets.
            if spec~=build.spec then
                local title=spec.title or "Default"
                local link=(build.configListSpecialLinks or {})[title:match("{(%w+)}")]
                for _,key in ipairs(cfg.configSetOrderList) do
                    if (cfg.configSets[key].title or "Default")==title then id=key break end
                end
                if link then id=link.setId end
            end
            local valid=byConfig[id]
            if valid then
                for _,row in pairs(legacy) do
                    local node=spec.nodes[row[1]]
                    if not node or not node.isQuestReward then valid=nil break end
                end
                if valid then byTree[spec],used[id]=valid,true end
            end
        end
    end
    -- Consume every set at once. Otherwise switching configurations after
    -- clearing the last reward can silently grant it again on reload.
    for id in pairs(byConfig) do
        local input=cfg.configSets[id].input
        for key in pairs(legacy) do
            -- Keep unmapped values inert. ConfigTab drops unknown false booleans.
            if not used[id] and input[key]~=nil then input["zhLegacy:"..key]=tostring(input[key]) end
            input[key]=nil
        end
    end
    cfg:ResetUndo()
    return byTree
end

function M.load(tab, fileName, name)
    local build = tab.build
    local xml=tab.importCodeXML
    local char=not xml and tab.zhCharacter
    if build.importTab~=tab or not build.savers or not (xml or char) then return false end
    local partial,carry=sync.partial(tab),keeping(tab) and squire.references(build)
    if partial and not char then
        local ok, merged = pcall(sync.merge, build, xml)
        if not ok or not merged then
            main:OpenMessagePopup(L("未更新角色","Sync cancelled"),
                L("请使用同版本且包含装备、技能和天赋的完整 PoB2 存档或流派码。\n当前流派保持不变。",
                  "Use a complete PoB2 build of the same version with items, skills and passives.\nYour build was not changed."))
            return false
        end
        xml = merged
    end
    local rewards = M.selected(tab) and M.snapshot(build.spec) or nil
    local link = tab.importCodeSite and tab.controls.importCodeIn.buf or nil
    -- The engine reuses the BUILD singleton. Keep an in-memory rollback
    -- point in case a section loader fails after the XML preflight.
    local oldFile,oldName,oldLink = build.dbFileName,build.buildName,build.importLink
    local oldView,oldUnsaved,oldMode,oldArgs = build.viewMode,build.unsaved,main.newMode,main.newModeArgs
    local ok,backup = pcall(build.SaveDB, build, "code")
    if not ok or not backup then
        main:OpenMessagePopup(L("已取消导入","Import cancelled"),
            L("无法备份当前流派，请先检查并保存。","Unable to back up the current build. Check and save it first."))
        return false
    end
    build:Shutdown()
    local loaded = pcall(function()
        if char then xml=squire.render(build,char,partial and backup) end
        if carry then xml=squire.keep(xml,backup,carry) end
        build:Init(fileName,name,xml,false,link,rewards)
        if build.savers and build.abortSave==false then squire.finish(build) end
    end)
    if loaded and build.savers and build.abortSave==false then return true end
    if build.savers then build:Shutdown() end
    main.newMode,main.newModeArgs=oldMode,oldArgs
    build:Init(oldFile,oldName,backup,false,oldLink)
    build.viewMode,build.modFlag,build.unsaved=oldView,oldUnsaved,oldUnsaved
    main:OpenMessagePopup(L("已取消导入","Import cancelled"),
        L("无法加载此流派，已恢复导入前的内容。","Could not load this build. Restored your previous data."))
    return false
end

function M.openNew(tab)
    local revision=tab.zhImportRevision
    local function apply()
        if revision==tab.zhImportRevision and M.load(tab,false,"Imported build") then tab.build.viewMode="TREE" end
    end
    if tab.build.unsaved then
        main:OpenConfirmPopup("Build Import",colorCodes.WARNING ..
            L("当前流派有未保存的修改。^7\n继续将放弃这些修改并打开新流派。可取消后先保存。",
              "You have unsaved changes.^7\nContinuing will discard them and open a new build. Cancel to save first."),
            L("放弃并导入","Discard and import"),apply)
    else
        apply()
    end
end

local function applyRewards(spec, rewards, fromCharacter)
    -- These are detached, free nodes. Do not change connected passives.
    for id,node in pairs(spec.nodes) do
        if node.isQuestReward then
            if node.alloc or spec.hashOverrides[id] then spec:DeallocSingleNode(node) end
            local saved=rewards[id]
            if saved and (not saved.effect or spec:SwitchVariantNode(id,saved.effect)) then
                node.alloc,node.allocMode=true,0
                spec.allocNodes[id]=node
            end
        end
    end
    spec:BuildAllDependsAndPaths()
    if not fromCharacter then spec:ResetUndo() end
    spec.build.buildFlag=true
end

function M.restore(build, rewards, fromCharacter)
    if not fromCharacter then squire.restore(build) end
    local byTree=fromCharacter and {} or legacyByTree(build)
    -- The import checkbox always affects only the active destination tree.
    if rewards then byTree[build.spec]=rewards end
    for spec,values in pairs(byTree) do applyRewards(spec,values,fromCharacter) end
end

return M
