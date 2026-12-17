-- Run through the native Import/Export controls in a disposable profile.
return function(load, output)
    local xml = [=[<PathOfBuilding2>
  <Build targetVersion="0_1" className="Sorceress" level="60" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
</PathOfBuilding2>]=]
    local keys, spirit, options = {}, {}, {}
    for _,q in ipairs(data.questRewards) do
        if q.useConfig ~= false and (q.Options or q.Stat) then
            local k = "quest"..q.Description..q.Area..q.Info
            keys[#keys+1] = k
            if q.Options then options[k] = q.Options[1] end
            if q.Stat and q.Stat:find(" to Spirit",1,true) then spirit[#spirit+1] = k end
        end
    end
    assert(#keys==17 and #spirit==3)
    local function set(values)
        local cfg = build.configTab
        for k,v in pairs(values) do cfg.input[k] = v end
        cfg:UpdateControls()
        cfg:BuildModList()
    end
    local function expect(values)
        local cfg = build.configTab
        for k,v in pairs(values) do
            assert(cfg.input[k]==v, k.." got "..tostring(cfg.input[k]).." expected "..tostring(v))
            local ctl = assert(cfg.varControls[k])
            if type(v)=="boolean" then assert(ctl.state==v,k)
            else assert(ctl.list[ctl.selIndex].val==v,k) end
        end
    end
    local own, incoming = {}, {}
    for _,k in ipairs(keys) do
        if options[k] then own[k], incoming[k] = options[k], "None"
        else own[k], incoming[k] = true, false end
    end
    own[spirit[3]],incoming[spirit[3]] = false,true
    -- Include an explicit None in the retained set too.
    for _,k in ipairs(keys) do
        if options[k] then own[k],incoming[k] = "None",options[k];break end
    end
    local function questSpirit()
        return LoadModule("Adapter/GearAdvisor/Report").new(build):questSpirit()
    end
    local origOpen, origInflate, origConfirm, origFetch, origURL = io.open, Inflate, main.OpenConfirmPopup, buildSites.DownloadBuild, OpenURL
    local pref, confirm, warning, callback, opened
    io.open = function(name,access)
        if name~=main.userPath.."PoB2-keep-quest-rewards.txt" then return origOpen(name,access) end
        if access=="rb" and not pref then return nil end
        return {write=function(_,s) pref=s;return true end,read=function() return pref end,close=function() return true end}
    end
    main.OpenConfirmPopup = function(_,title,msg,_,fn) assert(title=="Build Import");warning,confirm=msg,fn end
    buildSites.DownloadBuild = function(_,_,fn) callback=fn end
    OpenURL = function(link) opened=link end
    -- HeadlessWrapper has no zlib binding. Keep real base64, parsing, build
    -- creation, controls, calculations, persistence and confirmation paths.
    Inflate = function(bytes) return bytes end
    local function encode(str) return (common.base64.encode(str):gsub("%+","-"):gsub("/","_")) end
    local function click(c)
        local old = GetCursorPos
        local x,y = c:GetPos()
        GetCursorPos = function() return x+4,y+4 end
        assert(c:IsMouseOver() and c:IsEnabled())
        c:OnKeyDown("LEFTBUTTON")
        c:OnKeyUp("LEFTBUTTON")
        GetCursorPos = old
    end
    load(xml)
    local cfg=build.configTab
    set(incoming)
    local other = cfg:NewConfigSet(3,"Incoming")
    cfg:SetActiveConfigSet(other.id)
    set(incoming)
    cfg.input.resistancePenalty=-20
    build.characterLevel=82
    local code=encode(assert(build:SaveDB("code")))
    local function current()
        build:Shutdown()
        build:Init(main.buildPath.."Current.xml","Current",xml)
        build.viewMode="IMPORT"
        runCallback("OnFrame")
        local c=build.importTab.controls
        assert(c.importCodeMode.selIndex==1 and c.keepQuestRewards)
        set(own)
        return c
    end
    local c=current()
    c.cnConverter.onClick()
    assert(opened=="https://poe2db.tw/cn/account")
    c.importCodeIn:SetText("https://www.wegame.com.cn/helper/poe2/#/share/example",true)
    assert(not build.importTab.importCodeValid and build.importTab.importCodeDetail:find("PoB Code",1,true))
    c.importCodeIn:SetText(code,true)
    assert(build.importTab.importCodeValid and not c.keepQuestRewards.state)
    click(c.keepQuestRewards)
    assert(pref=="on" and questSpirit()==60)
    c.importCodeMode:SetSel(3)
    assert(not c.keepQuestRewards:IsEnabled() and not c.keepQuestRewards.state)
    local compared=false
    build.compareTab.ImportBuild=function(_,bytes) compared=bytes:find('title="Incoming"',1,true)~=nil;return true end
    c.importCodeGo.onClick()
    assert(compared and not confirm)
    expect(own)
    c.importCodeMode:SetSel(1)
    assert(c.keepQuestRewards.state)
    c.importCodeIn.enterFunc()
    assert(confirm and warning:find("任务奖励",1,true))
    expect(own) -- no changes until confirmed
    confirm()
    confirm=nil
    expect(own)
    assert(questSpirit()==60 and build.characterLevel==82)
    assert(build.configTab.activeConfigSetId==3 and build.configTab.input.resistancePenalty==-20)
    for k,v in pairs(incoming) do assert(build.configTab.configSets[1].input[k]==v,k) end
    local stats=build.calcsTab.mainOutput.Spirit
    assert(type(stats)=="number")
    load(assert(build:SaveDB("code")))
    expect(own)
    assert(build.calcsTab.mainOutput.Spirit==stats)
    -- In a new build, retaining rewards is a separate one-time choice.
    c=build.importTab.controls
    assert(c.importCodeMode.selIndex==2 and not c.keepQuestRewards.state)
    c.importCodeIn:SetText(encode(xml),true)
    click(c.keepQuestRewards)
    build.unsaved=true
    c.importCodeGo.onClick()
    assert(confirm and warning:find("未保存",1,true) and build.importTab.controls==c)
    confirm()
    confirm=nil
    expect(own)
    assert(questSpirit()==60 and not build.dbFileName)
    c=build.importTab.controls
    assert(not c.keepQuestRewards.state and pref=="on")
    c.importCodeIn:SetText(code,true)
    build.unsaved=false
    c.importCodeGo.onClick()
    expect(incoming)
    assert(questSpirit()==40)
    -- Normal sharing links use the same restore path. A stale download may
    -- not prompt the user or apply rewards to another build.
    c=current()
    local link="https://poe2db.tw/pob/example"
    c.importCodeIn:SetText(link,true)
    c.importCodeGo.onClick()
    assert(callback and not c.keepQuestRewards:IsEnabled())
    c=current()
    callback(true,code)
    assert(not confirm and c==build.importTab.controls)
    c.importCodeIn:SetText(link,true)
    c.importCodeGo.onClick()
    callback(true,code)
    assert(confirm and c.keepQuestRewards.state)
    confirm()
    expect(own)
    assert(build.characterLevel==82 and build.configTab.activeConfigSetId==3)
    c=build.importTab.controls
    build.importTab:ImportQuestRewardConfig({})
    build.importTab:ImportQuestRewardConfig(nil)
    expect(own)
    click(c.keepQuestRewards)
    assert(pref=="off")
    c.importCodeIn:SetText(code,true)
    c.importCodeGo.onClick()
    confirm()
    expect(incoming)
    assert(questSpirit()==40)
    io.open, Inflate, main.OpenConfirmPopup, buildSites.DownloadBuild, OpenURL = origOpen, origInflate, origConfirm, origFetch, origURL
    output("IMPORT",#keys,"quest rewards, profile preference, missing Config, multiple sets, new/current/compare/link, reload")
end
