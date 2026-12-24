-- Morior Invictus: recover socket metadata BEFORE the native item parser
-- consumes the rune lines. Never clone a Life/Resist/Spirit bonus onto the
-- character. CalcSetup already counts one non-empty socket per item.runes[i].
local CN=LoadModule("Adapter/CalcFixes/CraftRegaliaCN")
local R={marker="Filled Augment (count only)"}
local title="Morior Invictus"
local slot="RunesSocketedInBody Armour"
function R.is(item)
    return item and item.title==title and item.base and item.base.type=="Body Armour"
        and (item.rarity=="UNIQUE" or item.rarity=="RELIC")
end
function R.count(item)
    local n=0
    for i=1,item.itemSocketCount or 0 do
        local name=item.runes and item.runes[i]
        if name and name~="None" then n=n+1 end
    end
    return n
end

-- Display only the chest rolls, separately from the runes and increases
-- on the character. The native modifier list already reflects variants.
local labels={
    Life={"生命","Life"}, Mana={"魔力","Mana"}, Spirit={"精魂","Spirit"},
    Str={"全属性","Attributes"}, StunThreshold={"晕眩阈值","Stun threshold"},
    LifeRegen={"每秒生命回复","Life/s"}, ElementalResist={"元素抗性","Ele res","%"},
    ChaosResist={"混沌抗性","Chaos res","%"}, Armour={"全局三防","Defences","%"},
    CritMultiplier={"受暴击伤害加成","Enemy crit bonus","%"},
}
function R.describe(item)
    local count=R.count(item)
    local lang=ZhCN.active and 1 or 2
    local parts={(ZhCN.active and "华服已镶嵌 " or "Filled ")..count.."/"..(item.itemSocketCount or 0)}
    for _,parent in ipairs(item.modList or {}) do
        local mod=parent.name=="EnemyModifier" and parent.value.mod or parent
        local label=labels[mod.name]
        if label and type(mod.value)=="number" then
            for _,tag in ipairs(mod) do
                if tag.type=="Multiplier" and tag.var==slot then
                    parts[#parts+1]=label[lang]..string.format(" %+g",mod.value*count)..(label[3] or (mod.type=="INC" and "%") or "")
                    break
                end
            end
        end
    end
    return table.concat(parts,"    ")
end

local function translate(line)
    if line:find("[\128-\255]") then
        local name=line:match("^Rune:%s*(.+)$")
        if name then return "Rune: "..CN.line(name) end
        local tags,rest=line:match("^({.-})([^{}]+)$")
        if tags then return tags..(tags:find("{rune}",1,true) and CN.rune(rest) or CN.line(rest)) end
        return CN.line(line)
    end
    return line
end

local function rawTitle(raw)
    if not raw or #raw>131072 then return end
    local first=raw:sub(1,512)
    if first:find(title,1,true) then return true end
    if first:find("[\128-\255]") then
        for line in first:gmatch("[^\r\n]+") do
            if CN.title(line:match("^%s*(.-)%s*$")) then return true end
        end
    end
end

-- A few exports write one identical {rune} line per socket. The stock
-- aggregate solver takes the max of these rows. Coalesce only identical
-- single-stat lines for which the item data confirms a single-line rune.
local function recoverRepeated(rows,count)
    if #rows<2 or #rows>count then return end
    for i=2,#rows do if rows[i]~=rows[1] then return end end
    local found
    for name,def in pairs(data.itemMods.Runes) do
        local mod=def.armour or def["body armour"]
        if mod and #mod==1 and mod[1]==rows[1] and mod.type=="Rune" and not mod.limit then
            if found then return end
            found=name
        end
    end
    return found
end

function R.raw(raw)
    if not rawTitle(raw) then return raw end
    local lines,runes,stats={}, {}, {}
    local sockets,base,filled=0,nil,0
    for s in raw:gmatch("[^\n\r]+") do
        local line=translate(s:match("^%s*(.-)%s*$"))
        if line=="Grand Regalia" or line:match("^Rune%a+ Grand Regalia$") then base=#lines+1 end
        if line:find("^Sockets:") then
            if line:find("J") then return raw end
            local _,n=line:sub(9):gsub("S","")
            sockets=n
        end
        local name=line:match("^Rune:%s*(.+)$")
        if name then
            runes[#runes+1]=name
            if name~="None" then filled=filled+1 end
        end
        local effect=line:match("^{.-rune}([^{}]+)$")
        if effect then stats[#stats+1]=effect end
        -- Preserve existing variant tags, disabled lines, affix ranges and
        -- the original numeric rolls. Map only known full suffix aliases.
        line=line:gsub(" per Socket filled by an Augment$"," per Socket filled")
                 :gsub(" per [Ss]ocketed [Aa]ugment$"," per Socket filled")
                 :gsub(" per [Ff]illed [Ss]ocket$"," per Socket filled")
        lines[#lines+1]=line
    end
    if not base or #runes>6 then return raw end
    if sockets==0 or #runes>sockets then
        sockets=math.max(4,#runes)
        for i,s in ipairs(lines) do if s:match("^Sockets:") then lines[i]="" end end
        table.insert(lines,base+1,"Sockets:"..(" S"):rep(sockets))
    end
    if filled==0 and #stats>0 then
        -- Without names a non-empty list of "None" prevents the engine's
        -- own rune solver from ever seeing the supplied stats.
        for i,line in ipairs(lines) do if line=="Rune: None" then lines[i]="" end end
        local name=recoverRepeated(stats,sockets)
        if name then
            for _=1,#stats do table.insert(lines,base+2,"Rune: "..name) end
        end
    end
    return table.concat(lines,"\n")
end

-- ImportTab normally compacts all augments, silently dropping entries
-- without baseType and losing gaps. Rebuild the local socket array from
-- server positions. Never infer occupancy from the number of empty sockets.
function R.import(input)
    if not input or not CN.title(input.name or "") then return input end
    local d=copyTable(input)
    d.name=title
    d.typeLine=CN.line(d.typeLine and d.typeLine~="" and d.typeLine or d.baseType or "")
    d.baseType=d.typeLine
    d.frameType=tonumber(d.frameType) or tonumber(d.frameTypeId) or 3
    d.ilvl=tonumber(d.ilvl) or 0
    for _,key in ipairs({"explicitMods","implicitMods","runeMods","enchantMods"}) do
        local convert=key=="runeMods" and CN.rune or translate
        for i,row in ipairs(d[key] or {}) do
            if type(row)=="table" then
                if row.description then row.description=convert(row.description) end
                if key=="runeMods" or key=="enchantMods" then d[key][i]=row.description end
            elseif type(row)=="string" then d[key][i]=convert(row) end
        end
    end
    for _,row in ipairs(d.properties or {}) do
        if CN.line(row.name)=="Quality" then row.name="Quality" end
    end
    local sockets=d.sockets or {}
    for _,socket in ipairs(sockets) do if socket.type=="jewel" then return input end end
    local indexed={}
    for i,sub in ipairs(d.socketedItems or {}) do
        local n=(tonumber(sub.socket) or i-1)+1
        if n<1 or n>6 or n%1~=0 or indexed[n] then return input end
        local name=sub.baseType
        if not name or name=="" then name=sub.typeLine end
        if not name or name=="" then name=sub.name or "" end
        indexed[n]=name~="" and CN.line(name) or R.marker
        for j=#sockets+1,n do sockets[j]={type="rune",group=j-1} end
    end
    if not input.sockets or #input.sockets==0 then
        for j=#sockets+1,4 do sockets[j]={type="rune",group=j-1} end
    end
    d.sockets=sockets
    d.socketedItems={}
    for i=1,#sockets do
        d.socketedItems[i]={baseType=indexed[i] or "None",socket=i-1}
    end
    return d
end

-- In 0.26.0 Item:BuildModListForSlotNum only resolves top-level tags.
-- CritMultiplier inside EnemyModifier must look at the player's chest.
-- Only touch the unresolved placeholder on the freshly created list.
local function fixCrit(list)
    for _,mod in ipairs(list) do
        local sub=mod.name=="EnemyModifier" and mod.value.mod
        if sub and sub.name=="CritMultiplier" then
            for _,tag in ipairs(sub) do
                if tag.type=="Multiplier" and tag.var=="RunesSocketedIn{SlotName}" then
                    tag.var,tag.actor=slot,"player"
                end
            end
        end
    end
end

function R.install()
    if not common.classes.Item then new("Item") end
    local class=common.classes.Item
    local constructor,parse,make=class.Item,class.ParseRaw,class.BuildModListForSlotNum
    local function item(self,raw,...)
        -- sanitiseText is byte-oriented. Translate first so it cannot
        -- damage Chinese names and affixes on the way into the parser.
        if raw and rawTitle(raw) and raw:find("[\128-\255]") then raw=R.raw(raw) end
        return constructor(self,raw,...)
    end
    local function fromRaw(self,raw,...)
        return parse(self,R.raw(raw),...)
    end
    local function buildList(self,...)
        local list=make(self,...)
        if R.is(self) then fixCrit(list) end
        return list
    end
    class.Item,class.ParseRaw,class.BuildModListForSlotNum=item,fromRaw,buildList
    return function()
        if class.Item==item then class.Item=constructor end
        if class.ParseRaw==fromRaw then class.ParseRaw=parse end
        if class.BuildModListForSlotNum==buildList then class.BuildModListForSlotNum=make end
    end
end

return R
