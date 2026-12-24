-- Full ImportTab integration with disposable saved builds. External calls are
-- intercepted; the real tab, plugin popup, XML, controls and calculations run.
return function(load,output,switch)
    local incoming = [[<PathOfBuilding2>
<Build targetVersion="0_1" className="Sorceress" level="82" characterLevelAutoMode="false" mainSocketGroup="1"/>
<Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
<Gem nameSpec="Fireball" skillId="FireballPlayer" enabled="true" level="12" quality="10"/>
</Skill></SkillSet></Skills>
<Notes>foreign notes</Notes></PathOfBuilding2>]]
    local current = [[<PathOfBuilding2>
<Build targetVersion="0_1" level="60" className="Sorceress" characterLevelAutoMode="false" mainSocketGroup="1"/>
<Notes>original</Notes></PathOfBuilding2>]]
    load(incoming)
    build.spec:AllocNode(build.spec.nodes[55625])
    local xml=assert(build:SaveDB("code"))
    local code=common.base64.encode(xml):gsub("%+","-"):gsub("/","_")
    local manager=main.pluginManager
    assert(manager:enabled("character-sync") and manager:enabled("import-help"))
    local file=main.buildPath.."Current.xml"
    local function saved()
        build:Shutdown()
        build:Init(file,"Current",current)
        build.viewMode="IMPORT"
        runCallback("OnFrame")
        return build.importTab.controls
    end
    local c=saved()
    local oldURL,oldScript,oldInflate=OpenURL,LaunchSubScript,Inflate
    local oldOpen,oldConfirm=io.open,main.OpenConfirmPopup
    local opened,requested,confirm,warning
    local source=main.buildPath.."原版.xml"
    io.open=function(path,mode)
        if path~=source then return oldOpen(path,mode) end
        assert(mode=="rb")
        return {read=function() return xml end,close=function() return true end}
    end
    OpenURL=function(url) opened=url end
    LaunchSubScript=function(_,_,_,url) requested=url;return 8192 end
    Inflate=function(bytes) return bytes end
    main.OpenConfirmPopup=function(_,_,msg,_,callback) warning,confirm=msg,callback end
    local viewport={x=0,y=0,width=1600,height=960}
    local function click(ctl)
        local oldMouse=GetCursorPos
        local x,y=ctl:GetPos()
        GetCursorPos=function() return x+5,y+5 end
        assert(ctl:IsMouseOver() and ctl:IsEnabled())
        ctl:OnKeyDown("LEFTBUTTON")
        ctl:OnKeyUp("LEFTBUTTON")
        GetCursorPos=oldMouse
    end
    for key,topic in pairs({authenticateButton="local",ninjaProfile="ninja",cnConverter="cn",generateCodeByLink="share",
        importCodeHeader="import",keepQuestRewards="keep",syncOnly="keep",poe2ExportDesc="game"}) do
        click(c[key.."Help"])
        local dialog=assert(main.popups[1],key)
        assert(dialog.controls[topic]:GetProperty("locked"))
        dialog:Draw(viewport)
        ZhCN.active=false
        dialog:Draw(viewport)
        ZhCN.active=true
        assert(manager:enabled("import-help") and not opened and not requested)
        dialog.controls.close:Click()
        assert(not main.popups[1])
    end
    manager:show().controls.open5:Click()
    local pages=main.popups[1].controls
    assert(pages.import:GetProperty("locked"))
    pages.next:Click()
    assert(pages["local"]:GetProperty("locked"))
    pages.prev:Click()
    pages.go:Click()
    assert(build.viewMode=="IMPORT" and not main.popups[1])
    switch(false,"import-help")
    assert(not c.importCodeHeaderHelp:IsShown() and c.authenticateButton:IsShown())
    switch(true,"import-help")
    local url="https://poe.ninja/poe2/builds/test/character/Account-1234/Hero"
    c.importCodeIn:SetText(url.."?tracking=1",true)
    assert(not opened and not requested and not build.importTab.importCodeValid)
    click(c.importCodeGo)
    assert(opened==url and not requested and not confirm)
    opened=nil
    c.importCodeIn:SetText("https://www.wegame.com.cn/helper/poe2/#/share/example",true)
    assert(not opened and not requested)
    click(c.importCodeGo)
    assert(opened=="https://poe2db.tw/cn/account" and not requested)
    local cnURL="https://poe2db.tw/cn/qq_build?name=Example"
    local function start()
        c.importCodeIn:SetText(cnURL,true)
        requested=nil
        assert(build.importTab.importCodeValid)
        click(c.importCodeGo)
        assert(requested==cnURL and not c.importCodeGo:IsEnabled())
        local cb=launch.subScripts[8192].callback
        launch.subScripts[8192]=nil
        return cb
    end
    local response='<input id="pobCode" value="'..code..'">'
    local stale=start()
    c.importCodeIn:SetText("",true)
    c.importCodeIn:SetText(cnURL,true)
    stale(response)
    assert(not confirm and not build.importTab.importCodeXML)
    start()("<html></html>")
    assert(not confirm and c.importCodeGo:IsEnabled() and build.characterLevel==60)
    start()(response)
    assert(confirm and build.characterLevel==60)
    confirm()
    assert(build.characterLevel==82 and build.notesTab.controls.edit.buf=="foreign notes")
    assert(build.spec.allocNodes[55625] and build.calcsTab.mainOutput.Spirit==40)
    confirm=nil
    c=saved()
    build.spec:AllocNode(build.spec.nodes[46213])
    build.spec:AllocNode(build.spec.nodes[61559])
    assert(build.spec:SwitchVariantNode(61559,37405))
    local cfg=build.configTab
    cfg.input.resistancePenalty=-10
    local extra=cfg:NewConfigSet(4,"Manual")
    cfg:SetActiveConfigSet(extra.id)
    cfg.input.resistancePenalty=-20
    cfg.configSets[4].customModsList={{title="Mine", enabled=true, text="20% increased Damage"}}
    build.notesTab.controls.edit:SetText("local notes",true)
    click(c.authenticateButton)
    local localDialog=assert(main.popups[1]).controls
    localDialog.path:SetText(source,true)
    localDialog.read:Click()
    assert(not main.popups[1] and c.importCodeIn.buf=="原版.xml")
    assert(build.characterLevel==60 and not confirm)
    click(c.syncOnly)
    assert(c.keepQuestRewards.state and not c.keepQuestRewards:IsEnabled())
    c.importCodeMode:SetSel(3)
    assert(not c.syncOnly:IsEnabled() and not c.syncOnly.state and not c.keepQuestRewards.state)
    c.importCodeMode:SetSel(1)
    click(c.syncOnly)
    click(c.importCodeGo)
    assert(confirm and warning:find("仅更新角色",1,true) and build.characterLevel==60)
    confirm()
    confirm=nil
    assert(build.characterLevel==82 and build.dbFileName==file)
    assert(build.configTab.activeConfigSetId==4 and build.configTab.input.resistancePenalty==-20)
    assert(build.configTab.configSets[1].input.resistancePenalty==-10)
    assert(build.configTab.configSets[4].customModsList[1].text=="20% increased Damage")
    assert(build.notesTab.controls.edit.buf=="local notes")
    assert(build.skillsTab.socketGroupList[1].gemList[1].nameSpec=="Fireball")
    assert(build.calcsTab.mainOutput.TotalDPS>0)
    load(assert(build:SaveDB("code")))
    assert(build.configTab.activeConfigSetId==4 and build.notesTab.controls.edit.buf=="local notes")
    assert(build.spec.allocNodes[46213] and not build.spec.allocNodes[55625] and build.calcsTab.mainOutput.Spirit==30)
    assert(build.spec.hashOverrides[61559].variantEffectId==37405)
    c=saved()
    c.importCodeIn:SetText(common.base64.encode(current),true)
    click(c.syncOnly)
    click(c.importCodeGo)
    confirm()
    assert(main.popups[1] and build.importTab.controls==c and build.characterLevel==60)
    main:ClosePopup()
    local unknown=xml:gsub('treeVersion="[^"]+"','treeVersion="99_9"')
    assert(unknown~=xml)
    for _,broken in ipairs({unknown,"<broken/>",xml:gsub("<Tree .-</Tree>","<Tree/>",1).." "}) do
        c.importCodeIn:SetText(common.base64.encode(broken),true)
        assert(not c.importCodeGo:IsEnabled() and build.importTab.controls==c and build.savers)
    end
    local scope=LoadModule("Adapter/CalcFixes/SyncMain")
    assert(not scope.merge(build,xml:gsub("<Items .-</Items>","<Items/>",1)))
    assert(not scope.merge(build,xml:gsub("<Skills .-</Skills>","<Skills/>",1)))
    assert(not scope.merge(build,xml:gsub('activeItemSet="1"','activeItemSet="999"',1)))
    switch(false,"character-sync")
    assert(not c.syncOnly.state and not c.keepQuestRewards.state)
    assert(not c.syncOnly:IsShown() and not c.authenticateButton:IsShown() and c.cnConverter:IsShown())
    assert(c.importCodeHeaderHelp:IsShown())
    switch(true,"character-sync")
    -- A loader may fail even after structural validation. Restore unsaved
    -- edits in memory instead of dropping back to the build list.
    build.notesTab.controls.edit:SetText("unsaved rollback",true)
    build.unsaved=true
    local init=build.Init
    build.Init=function(self,...)
        self.Init=init
        main:SetMode("LIST")
        error("simulated error after shutdown")
    end
    c.importCodeIn:SetText(code,true)
    click(c.importCodeGo)
    confirm()
    assert(build.savers and build.characterLevel==60 and build.dbFileName==file)
    assert(build.notesTab.controls.edit.buf=="unsaved rollback" and build.unsaved and main.newMode~="LIST")
    assert(main.popups[1])
    main:ClosePopup()
    io.open,main.OpenConfirmPopup=oldOpen,oldConfirm
    OpenURL,LaunchSubScript,Inflate=oldURL,oldScript,oldInflate
    output("SYNC_HELP", "8 anchors, 7 bilingual pages, XML, links, stale requests, scope, notes, configs, toggles")
end
