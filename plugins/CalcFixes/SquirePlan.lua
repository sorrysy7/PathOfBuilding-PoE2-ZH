-- Private equipment selection. Do not add an ItemSet to ItemsTab: activating
-- one would also replace the Knight's equipment and the baseline calculation.
local Damage=LoadModule("Adapter/CalcFixes/SquireDamage")
local Gear=LoadModule("Adapter/CalcFixes/SquireGear")
local raws=LoadModule("Adapter/CalcFixes/SquireExample")
local Combat=LoadModule("Adapter/CalcFixes/SquireCombat")
local Plan={action=Combat.choose,slots={"Weapon 1","Weapon 2","Helmet","Body Armour","Gloves","Boots"}}
local section="SquirePlan"
local examples={}
local function example(slot)
    if raws[slot] and not examples[slot] then
        local item=new("Item"):Item(raws[slot])
        item:BuildModList()
        examples[slot]=item
    end
    return examples[slot]
end

-- No sample references, owner levels or bonuses for a character without gear.
function Plan.empty()
    local refs={}
    for _,slot in ipairs(Plan.slots) do refs[slot]=0 end
    local x=Damage.owner({})
    x.whirlLv,x.bellLv,x.bell,x.squireLv=0,1,false,0
    return {refs=refs,bases={},x=x,source="owner",fresh=true}
end

function Plan.example()
    local refs={}
    for _,slot in ipairs(Plan.slots) do refs[slot]=raws[slot] and -1 or 0 end
    return {refs=refs,bases={},x=Damage.example(),source="guide"}
end

function Plan.accept(item,slot,main)
    if not item or not item.base then return false end
    if slot=="Weapon 1" then return Gear.mainHand(item) end
    if slot=="Weapon 2" then return Gear.offHand(item,main) end
    return (slot=="Helmet" or slot=="Body Armour" or slot=="Gloves" or slot=="Boots") and item.type==slot
end

-- A native item id can be recycled after deletion. Keep an empty
-- reference stale until the user explicitly selects an item again.
function Plan.checkRefs(plan,tab)
    for i,slot in ipairs(Plan.slots) do
        local id=plan and plan.refs[slot]
        if id and id>0 and not tab.items[id] then plan.bases[slot]=nil end
        local saver=tab.build.savers[section]
        local a=saver and saver.snapshot
        local ref=a and tonumber(a["id"..i])
        if ref and ref>0 and not tab.items[ref] then a["base"..i]=nil end
    end
end

function Plan.items(plan,tab)
    local picked={}
    local missing=false
    for _,slot in ipairs(Plan.slots) do
        local id=plan.refs[slot]
        if id~=0 then
            local item=id==-1 and example(slot) or tab.items[id]
            if Plan.accept(item,slot,picked["Weapon 1"]) and (id==-1 or item.baseName==plan.bases[slot])
                and not (slot=="Weapon 2" and item==picked["Weapon 1"]) then
                picked[slot]=item
            else missing=true end
        end
    end
    return picked,missing
end

function Plan.pick(plan,slot,id,item)
    plan.refs[slot]=id
    plan.bases[slot]=id>0 and item.baseName or nil
    if slot=="Weapon 1" and item and (not item.base.tags.onehand or id==plan.refs["Weapon 2"]) then
        plan.refs["Weapon 2"],plan.bases["Weapon 2"]=0,nil
    end
end

function Plan.evaluate(plan,items)
    local gear=Gear.read(items)
    if plan.build and plan.skills then
        local r,why=Combat.run(plan,items,gear)
        return r,gear,why
    end
    -- The standalone guide has no character or active socket group.
    return (Damage.calc(plan.x,gear)),gear
end

-- Only save after explicit confirmation. Unknown data is never used as a
-- module name, item definition or path. All selections refer to this build.
local function persist(build,plan)
    local a={version="1",source=plan.source}
    a.gearSource=plan.gearSource
    a.extraActions=plan.extraActions and tostring(plan.extraActions) or nil
    a.action=plan.action
    a.actionPart=plan.action and plan.part and tostring(plan.part) or nil
    a.fresh=plan.fresh and "true" or nil
    -- Recompute combat overrides for each candidate. The file keeps the
    -- manual values, even if the current encounter temporarily hides them.
    for key,v in pairs(plan.x) do
        if plan.manualCombat and plan.manualCombat[key]~=nil then v=plan.manualCombat[key] end
        if key~="fireRes" and key~="coldRes" and key~="lightRes" then a[key]=tostring(v) end
    end
    -- Save only explicit manual corrections, never freeze the Knight's
    -- entire current output as an override on the next calculation.
    for key,v in pairs(plan.adjust or {}) do a["adjust"..key]=tostring(v) end
    for i,slot in ipairs(Plan.slots) do
        a["id"..i]=tostring(plan.refs[slot])
        a["base"..i]=plan.bases[slot]
    end
    build.savers[section]={ Save=function(_,node) node.attrib=a end, snapshot=a }
end

local bounds={
    squireLv={1,40},whirlLv={1,40},bellLv={1,40},quality={0,40},weakness={0,10},
    res={-200,100},chaosRes={-200,100},reduction={0,100},hits={1,30},spins={1,20},
    waves={0,10},uptime={0,100},ailments={0,3},rage={0,30},
}
local signed={inc=true,speed=true,critInc=true,nearInc=true,nearSpeed=true,nearCrit=true,haste=true}
function Plan.number(key,v)
    local bound=bounds[key]
    local n=tonumber(v)
    if not n or n~=n or n<(bound and bound[1] or signed[key] and -1000000 or 0) or n>(bound and bound[2] or 1000000) then return end
    if bound and n~=math.floor(n) then return end
    return n
end

function Plan.load(build)
    local saver=build.savers and build.savers[section]
    local a=saver and saver.snapshot
    if not a then
        for _,node in ipairs(build.xmlSectionList or {}) do
            if node.elem==section then a=node.attrib break end
        end
    end
    if not a or a.version~="1" then return end
    local plan=Plan.empty()
    local extra=tonumber(a.extraActions) or 0
    plan.extraActions=extra>=0 and extra<=5 and extra==math.floor(extra) and extra or 0
    if type(a.action)=="string" and #a.action<=128 and a.action:match("^[%w_]+$") then
        plan.action=a.action
        local part=tonumber(a.actionPart) or 0
        plan.part=part==math.floor(part) and part>=1 and part<=64 and part or nil
    end
    plan.fresh=a.fresh=="true"
    if a.gearSource=="import" or a.gearSource=="kept" or a.gearSource=="paste" or a.gearSource=="manual" then plan.gearSource=a.gearSource end
    plan.source=a.source=="owner" and "owner" or "guide"
    -- The upstream XML reader only accepts alphanumeric attribute names.
    plan.adjust={manualWhirl=Plan.number("whirlLv",a.adjustmanualWhirl),
        manualBell=Plan.number("bellLv",a.adjustmanualBell),
        manualQuality=Plan.number("quality",a.adjustmanualQuality)}
    for k,v in pairs(plan.x) do
        local raw=a["adjust"..k]
        if raw then
            if type(v)=="boolean" then
                if raw=="true" or raw=="false" then plan.adjust[k]=raw=="true" end
            else
                local n=tonumber(raw)
                if n and math.abs(n)<=1000000 then plan.adjust[k]=n end
            end
        end
        if type(v)=="boolean" then
            -- Older snapshots predate the target range toggle. Preserve
            -- the melee assumption unless the user explicitly opted out.
            if a[k]~=nil then plan.x[k]=a[k]=="true" end
        else plan.x[k]=Plan.number(k,a[k]) or 0 end
    end
    for i,slot in ipairs(Plan.slots) do
        local id=tonumber(a["id"..i])
        plan.refs[slot]=id and id>=-1 and id<=1000000 and id==math.floor(id) and id or 0
        plan.bases[slot]=a["base"..i]
    end
    return plan
end

function Plan.save(build,plan)
    persist(build,plan)
    build.modFlag=true
    build.buildFlag=true
end
function Plan.sample(slot) return example(slot) end
return Plan
