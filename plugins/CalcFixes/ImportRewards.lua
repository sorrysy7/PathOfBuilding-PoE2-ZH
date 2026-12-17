-- The 1.7 host loads this UI adapter even with calculation fixes disabled.
local sync = LoadModule("Adapter/CalcFixes/SyncMain")
local M = { route=sync.route, reset=sync.reset, action=sync.action }
local function L(zh, en)
    return ZhCN.active and zh or en
end

function M.instructions()
    if sync.enabled() then
        return L("选择角色来源，或在下方粘贴流派码和分享链接。无需登录。",
                 "Choose a source or paste a build code or link below. No login required.")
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

function M.warning(tab)
    if sync.partial(tab) then
        return colorCodes.WARNING .. L("仅更新角色：替换等级、天赋、装备和技能。^7\n保留当前配置、任务奖励和笔记。请确认是同一个角色。",
            "Replace level, trees, items and skills.^7\nKeep configurations, quest rewards and notes. Check the character first.")
    end
    if M.selected(tab) then
        return colorCodes.WARNING .. L("仅保留当前配置组的任务奖励。^7\n导入将覆盖当前流派的其他内容，建议先另存副本。",
            "Only the current configuration's quest rewards will be kept.^7\nOther build data will be replaced. Save a copy first.")
    end
    return colorCodes.WARNING .. L("导入将覆盖当前流派的全部内容，包括任务奖励。",
        "Warning:^7 Importing to the current build will erase ALL existing data for this build.")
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
        return L("将当前配置组的剧情奖励（含精魂、属性和可选奖励）带入导入后的活动配置组。\n覆盖当前流派时记住勾选状态。导入为新流派时需单独勾选。\n其他配置、天赋和装备仍按导入内容处理。",
            "Copy only the active configuration's quest rewards to the incoming active configuration.\nRemember this setting for replacements. New builds require explicit opt-in.\nOther settings, passives and gear follow the imported build.")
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
    local function refresh()
        keep.state = sync.partial(tab) or byMode[mode.selIndex]
    end
    mode.selFunc = function(index)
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

local function snapshot(cfg)
    local result = {}
    for _, q in ipairs(data.questRewards) do
        if q.useConfig ~= false and (q.Stat or q.Options) then
            local key = "quest" .. q.Description .. q.Area .. q.Info
            local value = cfg.input[key]
            if value == nil then value = cfg:GetDefaultState(key) end
            result[key] = value
        end
    end
    return result
end

function M.load(tab, fileName, name)
    local build = tab.build
    if build.importTab~=tab or not build.savers or not tab.importCodeXML then return false end
    local xml = tab.importCodeXML
    if sync.partial(tab) then
        local ok, merged = pcall(sync.merge, build, xml)
        if not ok or not merged then
            main:OpenMessagePopup(L("未更新角色","Sync cancelled"),
                L("请使用同版本且包含装备、技能和天赋的完整 PoB2 存档或流派码。\n当前流派保持不变。",
                  "Use a complete PoB2 build of the same version with items, skills and passives.\nYour build was not changed."))
            return false
        end
        xml = merged
    end
    local rewards = M.selected(tab) and snapshot(build.configTab) or nil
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
    local loaded = pcall(build.Init,build,fileName,name,xml,false,link,rewards)
    if loaded and build.savers and build.abortSave==false then return true end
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

function M.restore(cfg, rewards)
    for key, value in pairs(rewards) do cfg.input[key] = value end
    cfg:UpdateControls()
    cfg:BuildModList()
    cfg:ResetUndo()
end

return M
