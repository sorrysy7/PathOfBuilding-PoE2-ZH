-- Run through the native Import/Export controls in a disposable profile.
return function(load, output)
    local xml = [=[<PathOfBuilding2>
  <Build targetVersion="0_1" className="Sorceress" level="60" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
</PathOfBuilding2>]=]
    local keys,own,incoming={}, {}, {}
    for id,node in pairs(build.spec.nodes) do
        if node.isQuestReward then
            keys[#keys+1]=id
            if node.isMultipleChoiceVariant then
                own[id]=node.options[1].effectId
                incoming[id]=node.options[#node.options].effectId
            else
                own[id]=id~=55625 and id~=7753
                incoming[id]=id==55625
            end
        end
    end
    assert(#keys==19)
    own[64768]=false
    local function set(values)
        local spec=build.spec
        for id,val in pairs(values) do
            local node=assert(spec.nodes[id])
            if node.alloc then spec:DeallocSingleNode(node) end
            if val then
                spec:AllocNode(node)
                if type(val)=="number" then assert(spec:SwitchVariantNode(id,val)) end
            end
        end
        spec:BuildAllDependsAndPaths()
        build.buildFlag=true
    end
    local function expect(values,spec)
        spec=spec or build.spec
        for id,val in pairs(values) do
            local node=assert(spec.nodes[id])
            local effect=spec.hashOverrides[id] and spec.hashOverrides[id].variantEffectId
            assert((not not node.alloc)==(not not val),id.." allocation")
            assert((not not spec.allocNodes[id])==(not not val),id.." allocated list")
            assert(effect==(type(val)=="number" and val or nil),id.." choice")
            assert(node.allocMode==0,id.." scope")
        end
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
    local copied=build.treeTab:CopyTree(1,"Other tree")
    build.treeTab:SetActiveSpec(copied.id)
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
    assert(build.treeTab.activeSpec==2)
    expect(incoming,build.treeTab.specList[1])
    local stats=build.calcsTab.mainOutput.Spirit
    assert(stats==60,tostring(stats))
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
    -- The native character import replaces an existing tree in place.
    c=current()
    local char={class="Sorceress",level=77,name="Synthetic",league="Standard",jewels={},
        passives={jewel_data={},specialisations={},hashes={7753,52660},quest_stats={"3 Broken Boss Faces"},
            skill_overrides={["52660"]={name=build.spec.tree.nodes[52660].options[3].dn}}}}
    click(c.keepQuestRewards)
    build.importTab:ImportPassiveTreeAndJewels(char)
    expect(own)
    assert(build.configTab.placeholder.configBossFaceBroken==3 and questSpirit()==60)
    click(c.keepQuestRewards)
    build.importTab:ImportPassiveTreeAndJewels(char)
    expect({[7753]=true,[52660]=23584,[46213]=false})
    assert(questSpirit()==10)
    -- A legacy 0.26 config contains only changes from the old defaults.
    local legacy=[=[<Config activeConfigSet="1"><ConfigSet id="1">
       <Input name="questInterlude 3Kriar VillageLythara" boolean="false"/>
       <Input name="questAct 4Halls Of The DeadNgamahu&apos;s Test" string="+5 to Strength"/>
       <Input name="questAct 3Venom CryptsVenom Draught" string="25% increased Mana Regeneration Rate"/>
       <Input name="questInterlude 2QimahSeven Pillars" string="+5% to all Elemental Resistances"/>
    </ConfigSet></Config>]=]
    load((xml:gsub("</PathOfBuilding2>",function() return legacy.."</PathOfBuilding2>" end)))
    expect({[7753]=false,[44745]=false,[7855]=28411,[52660]=23584,[55625]=false})
    assert(questSpirit()==60 and build.calcsTab.mainOutput.Spirit==60)
    load(assert(build:SaveDB("code")))
    assert(questSpirit()==60 and build.calcsTab.mainOutput.Spirit==60)
    local none={}
    for _,id in ipairs(keys) do none[id]=false end
    set(none)
    load(assert(build:SaveDB("code")))
    assert(questSpirit()==0)
    -- Legacy rewards were config-wide. Migrate linked trees together and
    -- never apply stale inputs from an inactive configuration on reload.
    load(xml)
    local key="questAct 4Halls Of The DeadNgamahu's Test"
    local config=build.configTab
    config.input[key]="+5 to Strength"
    config:CopyConfigSet(1,"Alternate").input[key]="+5% to Fire Resistance"
    config:CopyConfigSet(1,"Unlinked")
    build.treeTab:CopyTree(1,"Alternate")
    load(assert(build:SaveDB("code")))
    expect({[7855]=28411,[55625]=true})
    expect({[7855]=47471,[55625]=true},build.treeTab.specList[2])
    assert(questSpirit()==100 and build.calcsTab.mainOutput.Spirit==100)
    build.configTab:SetActiveConfigSet(3)
    assert(build.configTab.input["zhLegacy:"..key]=="+5 to Strength")
    set(none)
    load(assert(build:SaveDB("code")))
    expect(none)
    expect({[7855]=47471,[55625]=true},build.treeTab.specList[2])
    assert(questSpirit()==0 and build.calcsTab.mainOutput.Spirit==0)
    -- A native tree alongside an empty one identifies a modern build.
    -- Neither tree may inherit old inputs from a stale configuration.
    build.configTab.input[key]="+5 to Strength"
    load(assert(build:SaveDB("code")))
    expect(none)
    expect({[7855]=47471,[55625]=true},build.treeTab.specList[2])
    build.treeTab:SetActiveSpec(2)
    runCallback("OnFrame")
    assert(questSpirit()==100 and build.calcsTab.mainOutput.Spirit==100)
    io.open, Inflate, main.OpenConfirmPopup, buildSites.DownloadBuild, OpenURL = origOpen, origInflate, origConfirm, origFetch, origURL
    output("IMPORT",#keys,"quest rewards, profile preference, missing Config, multiple sets, new/current/compare/link, reload")
end
