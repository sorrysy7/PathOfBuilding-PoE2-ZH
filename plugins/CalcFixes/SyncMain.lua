-- Independent, user-initiated import routes. The native tab owns the pending
-- input and its confirmation. Opening a link never changes a build.
local cn = LoadModule("Adapter/CalcFixes/CnImport")
local ninja = LoadModule("Adapter/CalcFixes/NinjaImport")
local saves = LoadModule("Adapter/CalcFixes/LocalSync")
local M = { id = "character-sync" }
local function L(zh,en) return ZhCN.active and zh or en end

function M.enabled()
    return main.pluginManager and main.pluginManager:enabled(M.id)
end

function M:init(app, manager)
    self.app, self.manager = app, manager
end

function M:shutdown()
    local build=self.app.modes.BUILD
    local tab=build and build.savers and build.importTab
    if not tab or not tab.controls.syncOnly then return end
    local sync=tab.controls.syncOnly
    sync.state=false
    sync.changeFunc()
    if tab.zhSource then tab.controls.importCodeIn:SetText("",true) end
end

function M:open()
    local build = self.app.mode=="BUILD" and self.app.modes.BUILD
    local tab = build and build.importTab
    if not tab or not build.savers then
        self.app:OpenMessagePopup(L("角色同步","Character sync"),
            L("先新建或打开一个流派，再从「导入/导出」选择角色来源。",
              "Create or open a build, then choose a source on Import/Export."))
        return
    end
    build.viewMode="IMPORT"
    if tab.importCodeFetching then return end
    saves.open(tab, self.manager:guard(M.id, function(xml, name)
        if build.importTab ~= tab or not build.savers then return end
        -- A file name is a local display label only. It is never an import URL.
        tab.controls.importCodeIn:SetText(name:gsub("%^","")..".xml", false)
        M.reset(tab)
        tab.importCodeJson, tab.importCodeSite = nil, nil
        tab.importCodeXML, tab.importCodeValid = xml, true
        tab.zhSource = "local"
        tab.importCodeDetail = colorCodes.POSITIVE .. L("已读取存档，选择导入方式","Save ready. Select import mode.")
    end))
end

function M.reset(tab)
    tab.zhImportRevision = (tab.zhImportRevision or 0) + 1
    tab.zhSource, tab.zhSourceURL = nil, nil
end

function M.route(tab, text)
    if not M.enabled() then return end
    local kind, url = cn.match(text)
    if not kind then
        url=ninja.parse(text)
        if url then kind="ninja" end
    end
    if not kind then return end
    tab.zhSource, tab.zhSourceURL = kind, url
    if kind=="poe2db" then
        tab.importCodeValid = true
        tab.importCodeDetail = colorCodes.POSITIVE .. L("编年史公开角色，点击导入","Public PoE2DB character")
    elseif kind=="wegame" then
        tab.importCodeDetail = colorCodes.WARNING .. L("去编年史转换为 PoB Code","Convert to PoB Code on PoE2DB")
    else
        tab.importCodeDetail = colorCodes.WARNING .. L("打开角色页，复制 PoB 码","Open profile and copy PoB code")
    end
    return true
end

local function actionLabel(tab)
    if tab.zhSource=="wegame" then return L("打开编年史","Open PoE2DB") end
    if tab.zhSource=="ninja" then return L("打开角色页","Open profile") end
end

function M.action(tab)
    if not tab.zhSource then return false end
    if not M.enabled() then return true end
    if tab.zhSource=="wegame" then OpenURL("https://poe2db.tw/cn/account")
    elseif tab.zhSource=="ninja" then ninja.open(tab.zhSourceURL)
    elseif tab.zhSource=="poe2db" and not tab.importCodeXML then
        local revision,source = tab.zhImportRevision,tab.zhSourceURL
        tab.importCodeFetching = true
        cn.download(source, function(ok, code)
            tab.importCodeFetching = false
            if tab.build.importTab~=tab or not tab.build.savers or revision~=tab.zhImportRevision or not M.enabled() then return end
            if ok then
                tab.zhReadCode(code)
                if tab.importCodeValid and tab.importCodeXML then
                    tab.zhSource="poe2db"
                    tab.importCodeDetail=colorCodes.POSITIVE .. L("已读取编年史角色","PoE2DB character ready")
                    tab.zhApply()
                    return
                end
                tab.zhSource,tab.zhSourceURL = "poe2db",source
            end
            tab.importCodeValid=true -- allow a retry after a network or parse error
            tab.importCodeDetail=colorCodes.NEGATIVE .. L("读取失败，请复制 PoB Code","Failed. Paste PoB Code instead.")
        end)
    else return false end
    return true
end

function M.partial(tab)
    local c=tab.controls
    return M.enabled() and c.syncOnly and c.syncOnly.state and c.importCodeMode.selIndex==1
        and tab.build.dbFileName and not tab.importCodeJson
end

-- Merge full character sections, never individual item or socket IDs.
-- Keep all local config sets, notes, party and tab settings. Reuse the
-- engine serializers so the profile is not mutated on a failed merge.
local function hasSet(section,key,active)
    if not section then return false end
    local wanted=section.attrib[active]
    local found,ids=false,{}
    for _,node in ipairs(section or {}) do
        if type(node)=="table" and node.elem==key then
            local id=tonumber(node.attrib.id)
            if not id or id<1 or id%1~=0 or ids[id] then return false end
            ids[id]=true
            if not wanted or id==tonumber(wanted) then found=true end
        end
    end
    return found
end

M.parse=saves.parse
function M.merge(build, bytes)
    local sections=saves.parse(bytes)
    if not sections or not hasSet(sections.Items,"ItemSet","activeItemSet")
        or not hasSet(sections.Skills,"SkillSet","activeSkillSet") or not sections.Tree
        or sections.Build.attrib.targetVersion~=build.targetVersion then return end
    local result = {elem="PathOfBuilding2",sections.Build}
    for key, saver in pairsSortByKey(build.savers) do
        if key=="Tree" or key=="Items" or key=="Skills" then
            table.insert(result,sections[key])
        elseif key~="SquirePlan" then
            local node={elem=key}
            saver:Save(node)
            if key=="Import" then node.attrib.importLink=nil end
            table.insert(result,node)
        end
    end
    -- The references are local to the incoming Items section. Reusing the
    -- old saver here could silently equip the Knight's new items by ID.
    if sections.SquirePlan then table.insert(result,sections.SquirePlan) end
    return common.xml.ComposeXML(result)
end

function M.attach(tab, readCode, apply)
    local c=tab.controls
    tab.zhReadCode,tab.zhApply=readCode,apply
    local button=c.authenticateButton
    button.width,button.height,button.y=168,20,-3
    button.label=function() return L("读取本地存档","Local PoB save") end
    button.onClick=function() main.pluginManager:open(M.id) end
    button.enabled=function() return not tab.importCodeFetching end
    button.shown=M.enabled
    button.tooltipText=function() return L("选择原版 PoB2 的 .xml 存档，读取后再确认导入。",
        "Read a local PoB2 XML file, then choose an import mode.") end
    c.ninjaProfile=new("ButtonControl"):ButtonControl({"TOPLEFT",c.characterImportAnchor,"TOPLEFT"},
        {202,-3,172,20},function() return L("国际服  poe.ninja","poe.ninja builds") end,function()
            if tab.zhSource~="ninja" or not ninja.open(tab.zhSourceURL) then OpenURL("https://poe.ninja/poe2/builds") end
        end)
    c.ninjaProfile.shown=M.enabled
    c.ninjaProfile.tooltipText=function() return L("在角色页复制 PoB 码。若码中缺少侍从装备，可从 Squire 复制物品后按 F6 粘贴。",
        "Copy the PoB code. If gear is missing, paste the Squire items in F6.") end
    local go=c.importCodeGo
    local label,enabled=go.label,go.enabled
    go.label=function() return not tab.importCodeFetching and M.enabled() and actionLabel(tab) or label() end
    go.enabled=function()
        if tab.zhSource and not M.enabled() then return false end
        return enabled() or not tab.importCodeFetching and actionLabel(tab)~=nil
    end
    local function caption() return L("仅更新角色","Character only") end
    local sync=new("CheckBoxControl"):CheckBoxControl({"TOPLEFT",c.importCodeMode,"BOTTOMLEFT"},{0,7,18},
        caption(),nil,function()
            return L("用于同一个角色。替换等级、天赋、装备和技能，保留所有配置组、任务奖励和笔记。\n需先保存当前流派，选择「导入到当前流派」。",
                "Replace level, trees, items and skills. Keep settings, rewards and notes.\nSave the current build first and choose Import to this build.")
        end,false)
    sync.shown=M.enabled
    sync.labelRight=true
    sync.label=function()
        sync.labelWidth=DrawStringWidth(14,"VAR",caption())+5
        return caption()
    end
    sync.enabled=function()
        return tab.build.dbFileName and c.importCodeMode.selIndex==1 and not tab.importCodeFetching and not tab.importCodeJson
    end
    c.syncOnly=sync
    c.syncHint=new("LabelControl"):LabelControl({"LEFT",sync,"RIGHT"},{136,0,0,14},function()
        if not tab.build.dbFileName or c.importCodeMode.selIndex~=1 then
            return "^8"..L("先保存流派，再选「导入到当前流派」即可使用。","Save first, then choose Import to this build.")
        end
        return "^8"..L("更新等级、装备、技能和天赋，保留配置、任务奖励和笔记。","Keep all configurations, quest rewards and notes.")
    end)
    c.sectionBuild.height=function() return M.enabled() and 207 or 182 end
end

return M
