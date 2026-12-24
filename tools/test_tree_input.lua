-- Run on the existing disposable parity build. Simulate GLFW's two
-- character notifications without requiring a real window or clipboard.
return function(build)
    local input = LoadModule("ZhCN/TreeInput")
    local tab = build.treeTab
    local field = tab.controls.treeSearch
    local viewer = tab.viewer
    local oldView, oldSearch, oldFlag = build.viewMode, viewer.searchStr, tab.searchFlag
    local oldFocus, oldBridge = tab.selControl, main.zhTreeInput
    local oldOnChar, oldKeyDown, oldPaste = main.OnChar, IsKeyDown, Paste
    local saved = build:SaveDB("tree-search")
    local notify, detached
    assert(not input.attach(main, function() error("GLFW unavailable") end))
    assert(main.OnChar == oldOnChar)
    local bridge = assert(input.attach(main, function(callback)
        notify = callback
        return function() assert(not detached) detached = true end
    end))
    main.zhTreeInput = bridge
    build.viewMode = "TREE"
    field:SetText("",true)
    tab:SelectControl(field)
    local function frame()
        runCallback("OnFrame")
        assert(not launch.promptMsg and field.buf == viewer.searchStr)
    end
    local function commit(cp,key)
        notify(nil,cp,0)
        runCallback("OnChar",key or "?")
    end
    local function matches(query)
        field:SetText(query,true)
        frame()
        assert(viewer.searchStrResults[45363], "Smash missing for " .. query)
    end
    commit(0x7838) -- 砸
    commit(0x788E) -- 碎
    frame()
    assert(field.buf=="砸碎" and field.caret==7)
    assert(viewer.searchStrResults[45363] and not viewer.searchStrResults[64284])
    commit(63,"?")
    commit(0x4F24,"伤") -- Do not duplicate input on a Unicode-aware host.
    commit(0x5BB3)
    frame()
    assert(field.buf=="砸碎?伤害")
    field:OnKeyDown("LEFT")
    assert(field.caret==11)
    field:OnKeyDown("DELETE")
    assert(field.buf=="砸碎?伤")
    field:OnKeyDown("BACK")
    assert(field.buf=="砸碎?" and field.caret==8)
    field:OnKeyDown("BACK")
    IsKeyDown = function(k) return k=="SHIFT" end
    field:OnKeyDown("LEFT")
    assert(field:GetSelText()=="碎")
    commit(0x788E)
    frame()
    assert(field.buf=="砸碎" and field.caret==7)
    IsKeyDown = function(k) return k=="CTRL" end
    Paste = function() return "近战 伤害 20%" end
    field:OnKeyDown("a")
    field:OnKeyDown("v")
    IsKeyDown, Paste = oldKeyDown, oldPaste
    frame()
    assert(field.buf=="近战 伤害 20%" and viewer.searchStrResults[45363])
    matches("近战伤害　20％")
    matches("Smash 近战")
    matches("Smash")
    matches("increased.melee.damage")
    matches("砸碎")
    tab:SelectControl(nil)
    notify(nil,0x7838,0)
    main:OnChar("?")
    assert(table.remove(main.inputEvents).key == "?", "Inactive search consumed a character")
    local config=build.configTab
    local search=config.controls.search
    local oldConfigFocus, oldQuery=config.selControl, search.buf
    build.viewMode="CONFIG"
    config:SelectControl(search)
    search:SetText("",true)
    commit(0x72C2)
    commit(0x6012)
    commit(0x7403)
    runCallback("OnFrame")
    assert(search.buf=="狂怒球" and config.varControls.useFrenzyCharges:IsShown())
    assert(not config.varControls.usePowerCharges:IsShown())
    config:SelectControl(oldConfigFocus)
    search:SetText(oldQuery,true)
    build.viewMode="TREE"
    if main.zhMagebloodBridge then
        local items=build.itemsTab
        local db=items.controls.uniqueDB
        local previousFocus=items.selControl
        local box=db.controls.search
        local query=box.buf
        build.viewMode="ITEMS"
        items:SelectControl(box)
        box:SetText("",true)
        for _,cp in ipairs({0x6CD5,0x5E08,0x4E4B,0x8840}) do commit(cp) end
        runCallback("OnFrame")
        assert(box.buf=="法师之血", "Unique search lost IME input")
        box:SetText(query,true)
        items:SelectControl(previousFocus)
        build.viewMode="TREE"
    end
    bridge:detach()
    bridge:detach()
    assert(detached and main.OnChar == oldOnChar)
    main.zhTreeInput = oldBridge
    field:SetText(oldSearch,true)
    tab:SelectControl(oldFocus)
    frame()
    build.viewMode, tab.searchFlag = oldView, oldFlag
    assert(build:SaveDB("tree-search") == saved, "Search changed the saved build")
end
