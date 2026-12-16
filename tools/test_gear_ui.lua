-- Run inside a disposable, already loaded headless build. Tests the actual
-- catalog, dialogs, click handlers and recalculation loop; no OS clipboard.
return function(build, synthetic, tools)
    local app, key = main, "gear-advisor"
    local manager = assert(app.pluginManager)
    local entry = assert(manager.byId[key])
    assert(manager:enabled(key) and not entry.instance, "Plugin should load on demand")
    local function frame()
        runCallback("OnFrame")
        assert(not entry.failed and not launch.promptMsg, "Plugin failed during a UI frame")
    end
    local function controls() return assert(app.popups[1]).controls end
    local function click(name)
        local b = assert(controls()[name], name)
        assert(b:IsEnabled() and b:IsShown(), name)
        b:Click()
        frame()
    end
    local function done()
        for i=1,600 do
            local s = assert(entry.instance).session
            if not s.busy then
                assert(s.message ~= "previewError" and s.message ~= "stepError")
                assert(s.failed == 0, "Candidate simulation failed")
                return s
            end
            frame()
        end
        error("Advisor did not finish")
    end
    local function amount(name, value)
        click(name)
        controls().input:SetText(value, true)
        click("save")
    end
    local equipment = build.itemsTab
    local before, revision = build:SaveDB("preview-test"), build.outputRevision
    runCallback("OnKeyDown","F8")
    frame()
    click("open1")
    dofile(tools.."/test_report_ui.lua")(build, entry.instance, click, frame, controls)
    click("manual")
    local s = done()
    if not s.examples then click("templates") done() end
    assert(#s.queue > 0 and #s.results > 0, "Missing reference items")
    local calc, base = build.calcsTab:GetMiscCalculator()
    local function equal(a,b)
        return a == b or a and b and math.abs(a-b) <= 1e-6 * math.max(1,math.abs(a))
    end
    for _,r in ipairs(s.results) do
        local output = calc({repSlotName=r.slot, repItem=r.item}, false)
        assert(equal(r.beforeDps,base.CombinedDPS) and equal(r.beforeEhp,base.TotalEHP))
        assert(equal(r.afterDps,output.CombinedDPS) and equal(r.afterEhp,output.TotalEHP))
    end
    click("best")
    local seen = {}
    for _,r in ipairs(s.results) do assert(not seen[r.slot]) seen[r.slot]=true end
    click("best")
    local function inspectFirst()
        local b,first=controls().item1,s.results[1]
        b.tooltipFunc(b.tooltip)
        assert(b.tooltip.tooltipHeader==first.item.rarity)
        local tab=s.scratch.itemsTab
        local current=tab.items[tab.slots[first.slot].selItemId]
        click("item1")
        assert(controls().copy and controls().itemCard.tooltip.tooltipHeader==first.item.rarity)
        assert((not not controls().currentCard)==(current~=nil))
        click("close")
    end
    inspectFirst()
    if s.valid>0 then
        click("step1")
        done()
        assert(#s.steps==1)
        click("history")
        click("close")
        click("undo")
        done()
        assert(#s.steps==0)
    end
    click("templates")
    done()
    local clipboard = Paste
    function Paste() return "invalid" end
    click("paste")
    assert(#s.pasted==0 and s.message=="invalid")
    local function pasteRing(name, life)
        function Paste()
            return "Rarity: RARE\n"..name.."\nIron Ring\nItem Level: 40\nImplicits: 0\n+"..life
                .." to maximum Life\n+200 to Intelligence\n+25% to Fire Resistance\n+25% to Cold Resistance"
        end
        click("paste")
        done()
    end
    pasteRing("Preview Alpha",76)
    click("paste")
    assert(#s.pasted==1 and s.message=="duplicate")
    Paste = clipboard
    click("defence")
    if synthetic then
        assert(s.valid==2, "Expected both ring slots")
        amount("price1", "0.1")
        amount("budget", "0.05")
        assert(s.valid==0)
        amount("budget","0.3")
        click("value")
        assert(s.valid==2 and s.results[1].score>0)
        click("step1")
        done()
        assert(#s.steps==1 and s.spent==0.1)
        pasteRing("Preview Beta",52)
        Paste = clipboard
        amount("price1","0.2")
        assert(s.valid==1 and s.results[1].slot~=s.steps[1].slot)
        assert(s.scratch.calcsTab.mainOutput.TotalEHP==s.results[1].beforeEhp)
        inspectFirst()
        click("step1")
        done()
        assert(#s.steps==2 and math.abs(s.spent-0.3)<1e-8)
        click("undo")
        done()
        assert(#s.steps==1 and s.valid==1)
        click("reset")
        done()
        assert(#s.steps==0 and s.spent==0)
    end
    click("clear")
    done()
    click("close")
    click("close")
    runCallback("OnKeyDown","F9")
    frame()
    assert(controls().manual and not entry.instance.overview.report.task)
    click("close")
    assert(build.itemsTab==equipment and build.outputRevision==revision)
    assert(before==build:SaveDB("preview-test"), "Gear planner changed the saved build")
    -- The only edit requires an explicit click. Use the cached draft so
    -- another full equipment scan is unnecessary.
    local view=entry.instance.overview
    local report=view.report
    local index=view.index
    local draft=report.drafts[report.key]
    if index and draft and draft.result then
        local tab=build.itemsTab
        local mode,undo,redo,dirty=build.viewMode,tab.undo,tab.redo,tab.modFlag
        local count=#tab.itemOrderList
        local list=tab.controls.itemList
        local equipped={}
        for name,slot in pairs(tab.slots) do equipped[name]=slot.selItemId end
        tab.undo,tab.redo={},{}
        tab:ResetUndo()
        -- Start in split view. Its Items list would be outside the viewport
        -- if we only scrolled inside the list and not the tab itself.
        local size=GetScreenSize
        GetScreenSize=function() return 780,610 end
        frame()
        runCallback("OnKeyDown","F9")
        frame()
        view:select(index,"craft")
        frame()
        assert(not report.task and report.drafts[report.key]==draft)
        -- Same slot and strategy, different base since the previous preview.
        local key="target:"..report.key
        s.pasted={{key=key,item=report.slots[index].entry.current}}
        click("try")
        assert(#s.pasted==1 and s.pasted[1].item==draft.result.item,"Stale six-affix candidate")
        done()
        click("close")
        assert(controls().copy)
        local systemCopy=Copy
        function Copy() error("Adding an item must not overwrite the clipboard") end
        -- Exercise the native mouse dispatcher, including the frame in which
        -- the modal closes and the Items tab takes over.
        local cursor=GetCursorPos
        local button=controls().copy
        local x,y=button:GetPos()
        GetCursorPos=function() return x+10,y+10 end
        frame()
        runCallback("OnKeyDown","LEFTBUTTON")
        frame()
        runCallback("OnKeyUp","LEFTBUTTON")
        frame()
        GetCursorPos=cursor
        frame()
        frame()
        Copy=systemCopy
        assert(not main.popups[1] and build.viewMode=="ITEMS")
        local item=assert(tab.items[list.selValue])
        assert(not entry.instance.reveal and isValueInArray(app.toastMessages,entry.instance.lastReceipt))
        assert(list.list[list.selIndex]==item.id)
        local visible=(list.selIndex-1)*list.rowHeight-list.controls.scrollBarV.offset
        assert(visible>=0 and visible+list.rowHeight<=list:GetRowRegion().height)
        local left=list:GetPos()
        assert(left>=0 and left+list:GetSize()<=app.screenW,
            ("New item is outside the viewport (x=%d, width=%d)"):format(left,app.screenW))
        GetScreenSize=size
        frame()
        assert(#tab.itemOrderList==count+1 and item~=draft.result.item and item.crafted)
        assert(item.raw==draft.result.item.raw and item.base==draft.result.item.base)
        local slot=report.slots[index].entry.name
        local set=tab.slots[slot].weaponSet
        if set then assert(entry.instance.lastReceipt:find(string.rep("I",set),1,true)) end
        assert(isValueInArray(tab.slots[slot].items,item.id))
        for name,id in pairs(equipped) do assert(tab.slots[name].selItemId==id) end
        local after=calc({repSlotName=slot,repItem=item},false)
        local row=draft.result.comparison
        assert(equal(row.afterDps,after.CombinedDPS) and equal(row.afterEhp,after.TotalEHP))
        tab:Undo()
        assert(#tab.itemOrderList==count and not tab.items[item.id])
        list:UpdateList()
        tab.undo,tab.redo,tab.modFlag=undo,redo,dirty
        build.viewMode=mode
        assert(before==build:SaveDB("preview-test"))
    end
    if synthetic then
        -- Exercise the actual quest checkbox in the disposable sample only.
        local report=entry.instance.overview.report
        local initial=report:questSpirit()
        for _,q in ipairs(build.data.questRewards) do
            if q.useConfig~=false and q.Stat and q.Stat:find("+30 to Spirit",1,true) then
                local ctrl=assert(build.configTab.varControls["quest"..q.Description..q.Area..q.Info])
                local previous=ctrl.state
                ctrl.state=not previous
                ctrl.changeFunc(ctrl.state)
                frame()
                assert(report:changed() and report:questSpirit()==initial+(previous and -30 or 30))
                ctrl.state=previous
                ctrl.changeFunc(previous)
                frame()
                assert(report:questSpirit()==initial)
                return
            end
        end
        error("Quest Spirit checkbox not found")
    end
end
