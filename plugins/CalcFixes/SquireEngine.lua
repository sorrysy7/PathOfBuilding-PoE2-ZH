-- 0.28 CALCULATOR adapter for one Squire skill. The caller supplies only
-- explicitly transferable bonuses. Never clone the Knight build (including
-- its active items, passives, buffs, other weapon sets or party members).
local Engine={}
local Skills=LoadModule("Adapter/CalcFixes/SquireSkills")
local slots={"Weapon 1","Weapon 2","Helmet","Body Armour","Gloves","Boots"}

local function privateList(src)
    if src then
        local dst=new("ModList"):ModList()
        for i,mod in ipairs(src) do dst[i]=copyTable(mod) end
        return dst
    end
end

-- Item:GetActiveModListForSlotNum can rebuild bonded modifiers in place.
local function privateItem(item,index)
    local instance=setmetatable(copyTable(item,true),getmetatable(item))
    if item.Object==item then instance.Object=instance end
    instance.id=item.id or index
    for _,key in ipairs({"weaponData","armourData","requirements"}) do
        if item[key] then instance[key]=copyTable(item[key]) end
    end
    instance.modList=privateList(item.modList)
    if item.slotModList then
        instance.slotModList={}
        for n,list in pairs(item.slotModList) do instance.slotModList[n]=privateList(list) end
    end
    return instance
end

local function gemInstance(db,entry,req)
    local id=entry.id
    local src=entry.gem or {}
    local effect=assert(db.skills[id],"unknown skill "..tostring(id))
    local gemId=src.gemId or db.gemForSkill[effect]
    local gemData=src.gemData or db.gems[gemId]
    -- Skills.entry includes corruption. Restore PoB's two separate fields
    -- so a +1 corruption is counted once, also in the level breakdown.
    local corrupt=src.corruptLevel or 0
    local level=entry.level or 1
    local index=req.skillStatSet or req.part
    local set=index and {[id]=index} or copyTable(src.statSet or {})
    return {
        enabled=true, enableGlobal1=true, enableGlobal2=true,
        skillId=id, gemId=gemId, gemData=gemData, grantedEffect=effect,
        nameSpec=effect.name, level=math.max(1,level-corrupt), quality=entry.quality or 0,
        qualityId=src.qualityId, corrupted=src.corrupted, corruptLevel=corrupt, statSet=set,
        skillPart=req.skillPart or src.skillPart, skillStageCount=req.skillStage or src.skillStageCount,
    }
end

local function one() return 1 end
local function newBuild(req)
    local original=req.build or req.env and req.env.build
    local db=original.data
    local party={Aura={},Curse={},Warcry={},Link={},modDB=new("ModDB"):ModDB(),output={}}
    party.modDB.actor=party
    local tab={items={},orderedSlots={},slots={},runeSlots={},GetWeaponSetCount=one}
    for i,name in ipairs(slots) do
        local slot={slotName=name,slotNum=i==2 and 2 or 1,weaponSet=i<3 and 1 or nil}
        tab.slots[name],tab.orderedSlots[i]=slot,slot
        local item=req.items[name]
        if item then
            local clone=privateItem(item,i)
            tab.items[i],slot.selItemId=clone,i
        end
    end
    local group={enabled=true,set1=true,gemList={gemInstance(db,req.skill,req)}}
    for _,entry in ipairs(req.supports or {}) do
        if Skills.proxyAllows(entry,req.skill) then
            group.gemList[#group.gemList+1]=gemInstance(db,entry,{})
        end
    end
    -- CalcPerform.mergeKeystones overwrites mod.source for item grants.
    -- Clone only keys requested by this equipment.
    local keys=setmetatable({}, {__index=function(t,name)
        local node=original.spec.tree.keystoneMap[name]
        if node then
            local clone={modList=privateList(node.modList)}
            t[name]=clone
            return clone
        end
    end})
    local class=0
    local tree={characterData={[class]={base_str=0,base_dex=0,base_int=0}},
        keystoneMap=keys,ascendancyMap={}}
    local b={
        zhSquireActor=true,mainSocketGroup=1,data=db,characterLevel=req.level or 1,
        outputRevision=0,spectreList={},beastList={},itemsTab=tab,
        partyTab={enemyModList={},actor=party},calcsTab={input={}},
        spec={curClassId=class,tree=tree,allocNodes={},nodes={},jewels={},
            allocatedMasteryTypes={},allocatedMasteryCount=0,allocatedMasteryTypeCount=0,
            allocatedNotableCount=0,allocatedSmithBodyArmourNodeCount=0,
            CollectGrantedPassiveNodesFromItems=function() return {} end},
        skillsTab={socketGroupList={group},GetSocketGroupWeaponSet=one},
        configTab={input=copyTable(req.configInput or {}),placeholder={},enemyLevel=req.enemyLevel,
            modList=copyTable(req.mods or {}),enemyModList=copyTable(req.enemyMods or {})},
    }
    -- SquireCompanionPlayer specifies 30% elemental resistance. Mirror
    -- CalcPerform.initMinionModDB: minion attacks do not test accuracy.
    b.configTab.input.resistancePenalty=30
    table.insert(b.configTab.modList,modLib.createMod("CannotBeEvaded","FLAG",true,"Minion Attacks always hit"))
    b.spec.build=b
    return b
end

local function run(req)
    local fits,reason=Skills.fits(req.skill,req.items)
    if not fits then return nil,reason end
    local calcs=require("Modules.CalcBase")
    local env=calcs.initEnv(newBuild(req),"CALCULATOR",{})
    env.triggerSourceCache={}
    local skill=env.player.mainSkill
    if not skill or skill.activeEffect.grantedEffect.id~=req.skill.id then
        return nil,"active skill unavailable"
    end
    if skill.disabled or skill.disableReason then return nil,skill.disableReason or "disabled" end
    calcs.perform(env)
    local applied={}
    for i,effect in ipairs(skill.effectList) do
        if i>1 then applied[#applied+1]=effect.grantedEffect.id end
    end
    return {output=env.player.output,skill=skill,supports=applied}
end

local busy=false
function Engine.run(req)
    if busy then return nil,"recursive calculation" end
    busy=true
    -- PoB indexes trigger and jewel caches by mode, even for nested
    -- calculations. Preserve the caller's entry on both success and error.
    local saved=GlobalCache.cachedData.CALCULATOR
    GlobalCache.cachedData.CALCULATOR={}
    local ok,value,reason=pcall(run,req)
    GlobalCache.cachedData.CALCULATOR=saved
    busy=false
    if not ok then return nil,tostring(value) end
    return value,reason
end

return Engine
