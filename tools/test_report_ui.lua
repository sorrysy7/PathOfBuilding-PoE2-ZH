-- The first view must be useful without pasted gear, prices or templates.
-- Use only the disposable headless instance created by check_parity.lua.
return function(build,instance,click,frame,controls)
    if ZhCN.active then
        local variant=ZhCN.translate("^xFFFF30Variant: Current (2 variants)")
        assert(variant:find("共 2 种",1,true) and not variant:find("variants"))
    end
    local view=assert(instance.overview)
    local r=view.report
    local function wait()
        for _=1,3000 do
            if not r.task then assert(not r.error,r.error) return end
            frame()
        end
        error("Gear analysis timeout")
    end
    wait()
    assert(view.screen=="home" and r.slots and #r.slots>0)
    assert(r.maxSpirit==110 and r.spirit>=0 and r.spirit<=r.maxSpirit)
    local previous,selected=0,nil
    for i,s in ipairs(r.slots) do
        if s.score then
            assert(s.score>=previous and s.score<=100)
            previous=s.score
        end
        if s.entry.current and #s.unique>0 and not selected then selected=i end
        assert(s.failed==0)
        if s.entry.base=="Weapon 1" and s.filtered>0 and not s.unique[1] and controls()["legend"..i] then
            click("legend"..i)
            assert(controls().empty and not controls().unique1)
            click("close")
        end
    end
    click("help")
    click("close")
    local function hover(key,item)
        local button=assert(controls()[key],key)
        assert(button.tooltipFunc and not button.tooltipText)
        local tip=button.tooltip
        button.tooltipFunc(tip)
        assert(tip.tooltipHeader==item.rarity and tip.color==colorCodes[item.rarity])
        assert(tip.center and #tip.lines>2 and tip.lines[1].text)
        local title=tip.lines[1]
        button.tooltipFunc(tip)
        assert(title==tip.lines[1],"Idle hover should not rebuild or recalculate")
        button:DrawTooltip(20,100,160,24,main.viewPort)
    end
    local function pinned(candidate,current)
        local c=controls()
        local card=assert(c.itemCard)
        if current then assert(c.copy,"Missing native item action") end
        assert(card.tooltip.tooltipHeader==candidate.rarity and card.tooltip.lines[1].text)
        if current then
            assert(c.currentCard.tooltip.tooltipHeader==current.rarity)
            local x=card:GetPos()
            local left=c.currentCard:GetPos()
            assert(left+c.currentCard.width<=x)
        else
            assert(not c.currentCard)
        end
        if c.scrollBar.enabled then
            main.popups[1]:ProcessInput({{type="KeyUp",key="WHEELDOWN"}},main.viewPort)
            assert(c.scrollBar.offset>0)
            frame()
        end
        click("close")
    end
    local index=selected or 1
    local slot=r.slots[index]
    local current=slot.entry.current
    if selected then
        hover("worn"..index,current)
        click("worn"..index)
        pinned(current)
    end
    click("legend"..index)
    assert(view.screen=="legend" and (controls().attack.locked or controls().survive.locked))
    click("attack")
    assert(controls().attack.locked)
    click("survive")
    assert(controls().survive.locked)
    if current then hover("equipped",current) end
    if controls().unique1 then
        assert(controls().copy1)
        local item=r:legendary(slot,"defence")[1].item
        local raw,mutated=item.raw,item.mutated
        hover("unique1",item)
        click("unique1")
        pinned(item,current)
        assert(item.raw==raw and item.mutated==mutated,"Tooltip changed a database item")
    end
    click("safe")
    click("safe")
    click("attack")
    click("right")
    click("left")
    assert(view.index==index)
    click("rare")
    wait()
    local draft=assert(r.drafts[r.key])
    if draft.result then
        assert(#draft.result.prefixes<=3 and #draft.result.suffixes<=3)
        hover("base",draft.result.item)
        -- Force a short viewport while creating the comparison popup.
        local screenH=main.screenH
        main.screenH=408
        controls().base:Click()
        main.screenH=screenH
        frame()
        assert(controls().scrollBar.enabled,"Long native item card should scroll")
        pinned(draft.result.item,current)
        local mod=controls().affix1 and "affix1" or "affix4"
        click(mod)
        click("close")
        assert(controls().copy and controls().try)
        click("damage")
        wait()
        click("level")
        wait()
        local target=r.drafts[r.key].result
        if target then assert(target.itemLevel==82) end
    else
        assert(draft.why and controls().failed)
    end
    click("close")
    assert(view.screen=="home" and controls().manual)
end
