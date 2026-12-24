-- The adapter is installed after the native cache, before the first tree.
-- Never replace a complete parse, including deliberately empty native lists.
local Gains = {}
function Gains.missing(line)
    local cache=modLib.parseModCache
    local saved=cache[line]
    if saved and saved[1] and not saved[2] then return false end
    cache[line]=nil
    local ok,mods,extra=pcall(modLib.parseMod,line)
    if ok and mods and not extra then return false end
    cache[line]=saved
    return ok and (not mods or extra~=nil)
end

-- Read only the gated rows that made it into this weapon set. Other
-- passives using e.g. LowLife must not surface the wrong actor's checkbox.
local function collect(mod,actor,out)
    for _,tag in ipairs(mod) do
        if tag.type=="MultiplierThreshold" and tag.var=="enemyDistance" then
            out.player.enemyDistance=true
        elseif tag.type=="ActorCondition" and tag.actor=="enemy" then
            out.enemy[tag.var]=true
        elseif tag.type=="Condition" then
            out[actor][tag.var]=true
        end
    end
    if type(mod.value)=="table" and mod.value.mod then
        collect(mod.value.mod,mod.name=="EnemyModifier" and "enemy" or "player",out)
    end
end

local function passiveKeys(env)
    local result={player={},enemy={}}
    for _,mods in pairs(env.modDB.mods) do
        for _,m in ipairs(mods) do
            if m[1] and m[1].var=="ZhConditionalGains" then collect(m,"player",result) end
        end
    end
    return result
end

local implicit={
    enemyDistance={"player","enemyDistance"},
    conditionEnemyPinned={"enemy","Pinned"},conditionEnemyArmourBroken={"enemy","ArmourFullyBroken"},
    conditionShapeshifted={"player","Shapeshifted"},companionInPresence={"player","CompanionInPresence"},
}
local function relevant(keys,entry)
    local link=implicit[entry.var]
    if link then return keys[link[1]][link[2]] end
    local function has(actor,value)
        if type(value)~="table" then return actor[value] end
        for _,key in ipairs(value) do if actor[key] then return true end end
    end
    return has(keys.player,entry.ifCond) or has(keys.enemy,entry.ifEnemyCond)
end

local function match(tab,entry)
    local state=modLib.zhPassives
    if not state or not state.enabled or not state.linked[entry.var] then return false end
    if tab.toggleConfigs then return true end
    local env=tab.build.calcsTab and tab.build.calcsTab.mainEnv
    if not env then return false end
    if not env.zhPassiveKeys then env.zhPassiveKeys=passiveKeys(env) end
    return relevant(env.zhPassiveKeys,entry) or false
end

local function condition(key,enemy)
    return function(_,mods,targets)
        local list=enemy and targets or mods
        list:NewMod("Condition:"..key,"FLAG",true,"Config",
            {type="Condition",var=enemy and "Effective" or "Combat"})
    end
end

function Gains.install(version)
    if version~="0.28.0" or modLib.zhPassives then return end
    local options=require("Modules.ConfigOptions")
    local state={count=0,charges=0,option="conditionZhSkillConsumedFrenzy",enabled=false,
        lines={},controls={},linked={},keys={player={},enemy={}},match=match}
    LoadModule("Adapter/CalcFixes/Passives")(function(line,...)
        if not Gains.missing(line) then return end
        assert(not state.lines[line],line)
        state.lines[line]={...}
        state.count=state.count+1
        if line:find("Skills that have consumed a Frenzy Charge",1,true) then state.charges=state.charges+1 end
        for _,m in ipairs(state.lines[line]) do collect(m,"player",state.keys) end
    end)
    if state.count==0 then return end

    local existing,insertions={},{}
    for _,v in ipairs(options) do
        if v.var then
            existing[v.var]=true
            if relevant(state.keys,v) then state.linked[v.var]=true end
        end
    end
    local function register(entry,after)
        if existing[entry.var] then return end
        existing[entry.var]=true
        entry.zhGains=state
        state.controls[entry.var]=entry
        state.linked[entry.var]=true
        insertions[after]=insertions[after] or {}
        table.insert(insertions[after],entry)
    end
    local function check(key,label,enemy,tooltip)
        if not state.keys[enemy and "enemy" or "player"][key] then return end
        local entry={var="condition"..key,type="check",label=label,tooltip=tooltip,apply=condition(key,enemy)}
        if enemy then entry.ifEnemyCond=key else entry.ifCond=key end
        register(entry, enemy and "conditionEnemyLowLife" or key=="ZhSkillConsumedFrenzy" and "overrideFrenzyCharges" or "conditionSurrounded")
    end
    local function choice(key,label,enemy,items)
        local keys,actions={},{}
        local choices={{val="NONE",label="Not simulated"}}
        for _,item in ipairs(items) do
            local name=item[1]
            if state.keys[enemy and "enemy" or "player"][name] then
                keys[#keys+1]=name
                actions[name]=condition(name,enemy)
                choices[#choices+1]={val=name,label=item[2]}
            end
        end
        if #keys==0 then return end
        local entry={var=key,type="list",label=label,defaultIndex=1,list=choices,
            apply=function(val,...) if actions[val] then actions[val](true,...) end end}
        if enemy then entry.ifEnemyCond=keys else entry.ifCond=keys end
        register(entry,enemy and "conditionEnemyLowLife" or "conditionSurrounded")
    end
    LoadModule("Adapter/CalcFixes/PassiveOptions")(check,choice)
    for name in pairs(insertions) do assert(existing[name],name) end
    for i=#options,1,-1 do
        local group=insertions[options[i].var]
        if group then for j=#group,1,-1 do table.insert(options,i+1,group[j]) end end
    end
    modLib.zhPassives=state
    return state
end

return Gains
