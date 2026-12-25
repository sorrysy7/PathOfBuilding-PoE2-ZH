-- Import one or more copied PoB items. Never read the clipboard on a timer,
-- and never scan the Knight's inventory to guess which items might belong here.
local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local Equipment=LoadModule("Adapter/GearAdvisor/Equipment")
local utf8=require("lua-utf8")
local M={}

local function parse(text)
    if type(text)~="string" or #text>196608 or text:find("%z") or not utf8.isvalid(text) then return end
    text=text:gsub("\r\n?","\n"):match("^%s*(.-)%s*$")
    if not text:match("^Rarity: ") then return end
    local parsed,count={},0
    local start=1
    repeat
        local last=text:find("\nRarity: ",start,true)
        local raw=text:sub(start,last and last-1 or -1):gsub("%s+$","")
        if #raw>32768 or count==6 then return end
        local item=new("Item"):Item(raw)
        if not item or not item.base or item.id then return end
        item:BuildModList()
        local slot=Plan.accept(item,"Weapon 1") and "Weapon 1"
            or Plan.accept(item,"Weapon 2") and "Weapon 2" or item.type
        if parsed[slot] or not Plan.accept(item,slot) then return end
        parsed[slot]=item
        count=count+1
        start=last and last+1
    until not start
    return parsed,count
end

function M.add(plan,tab,text)
    local ok,parsed,count=pcall(parse,text)
    if not ok or not parsed then return nil,"invalid" end
    local existing=Plan.items(plan,tab)
    local main=parsed["Weapon 1"] or (plan.refs["Weapon 1"]>0 and existing["Weapon 1"])
    if parsed["Weapon 2"] and not Plan.accept(parsed["Weapon 2"],"Weapon 2",main) then
        return nil,"offhand"
    end
    -- Check every item before committing. Do not mix real gear with the
    -- example by default. Re-pasting an identical equipped item is a no-op.
    local changed=false
    for _,slot in ipairs(Plan.slots) do
        local item=parsed[slot]
        if plan.refs[slot]==-1 then Plan.pick(plan,slot,0) end
        if item then
            local old=existing[slot]
            local same=false
            if old and old.id then
                local cloned,copy=pcall(Equipment.clone,old)
                same=cloned and copy and copy:BuildRaw()==item:BuildRaw()
            end
            if not same then
                tab:AddItem(item,true)
                Plan.pick(plan,slot,item.id,item)
                changed=true
            end
        end
    end
    if changed then
        tab:PopulateSlots()
        tab:AddUndoState()
        tab.controls.itemList:UpdateList()
    end
    plan.gearSource="paste"
    return count
end
return M
