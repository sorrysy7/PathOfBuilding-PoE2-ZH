-- Simplified Chinese display layer for PoB2 v0.26.0. Internal names, import,
-- saving and numeric calculations stay in the original English data model.
local render = LoadModule("ZhCN/Render")
local pack = LoadModule("ZhCN/Dict")
local dict, templates = pack.dict, pack.templates
local rules = LoadModule("ZhCN/Rules")
for k,v in pairs(rules.words) do dict[k]=v end
local nativeDraw, nativeWidth, nativeCursor = DrawString, DrawStringWidth, DrawStringCursorIndex
local zh = { active = true, generation = 0 }
local hot, hotFolded = {}, {}
local nonASCII = "[\128-\255]"
local function hasZH(s) return type(s)=="string" and s:find(nonASCII) end
local folded = {}
for k,v in pairs(dict) do
    local lower = k:lower()
    if folded[lower] == nil then folded[lower] = v
    elseif folded[lower] ~= v then folded[lower] = false end
end
local function look(s)
    local value=hot[s] or dict[s] or hotFolded[s:lower()] or folded[s:lower()]
    if value then return value end
    local base,rank=s:match("^(.-) ([IVX]+)$")
    if base and (hot[base] or dict[base]) then return (hot[base] or dict[base]).." "..rank end
end
local function atom(s)
    if s:find("^%s") or s:find("%s$") then s=s:match("^%s*(.-)%s*$") end
    return look(s)
end
local function stat(s)
    local a,b,c,e=s:match("^(%d+%.?%d*)%% ([a-z]+) (.+)$")
    if a then
        local verb=({increased="提高",reduced="降低",more="额外提高",less="额外降低"})[b]
        local obj=atom(c)
        if verb and obj then return obj..verb.." "..a.."%" end
    end
    a,b=s:match("^([+-]?%d+%.?%d*%%?) to (.+)$")
    if a and atom(b) then return atom(b).." "..a end
    a,b,c,e=s:match("^Adds ([%d.]+) to ([%d.]+) (%w+) [Dd]amage(.*)$")
    if a then
        local who=({[""]=" ",[" to Attacks"]="攻击",[" to Spells"]="法术"})[e]
        local obj=atom(c.." Damage")
        if who and obj then return (who==" " and "" or who).."附加 "..a.." 至 "..b.." 点"..obj end
    end
    a,b,c=s:match("^Leeches? ([%d.]+)%% of Physical (.-)amage as (%w+)$")
    if not a then a,b,c=s:match("^Leech ([%d.]+)%% of Physical (.-)amage as (%w+)$") end
    if a and atom(c) and (b=="D" or b=="Attack D") then return "偷取 "..a.."% 的物理"..(b=="D" and "" or "攻击").."伤害作为"..atom(c) end
    a,b=s:match("^Gain (%d+) (%w+) per enemy killed$")
    if a and atom(b) then return "每击杀一名敌人获得 "..a.." 点"..atom(b) end
    a,b=s:match("^([%d.]+) (Life Regeneration per second)$")
    if a then return "每秒再生 "..a.." 点生命" end
    if s:find("%d") and #s < 420 then
        local values={}
        local id=s:gsub("%d+%.?%d*",function(x)
            if x:sub(-1)=="." then values[#values+1]=x:sub(1,-2) return "@." end
            values[#values+1]=x return "@"
        end)
        local fmt=templates[id]
        if fmt then
            local n=0
            local resolved=fmt:gsub("@",function() n=n+1 return values[n] or "@" end)
            if n==#values then return resolved end
        end
    end
end
local function phrase(s)
    if s=="" or not s:find("%a") then return s end
    local generated=rules.dynamic(s,atom)
    if generated then return generated end
    local a,b=s:match("^You have (%d+) Weapon set (%d+) passives available$")
    if a then return "武器组 "..b.." 还有 "..a.." 点可用天赋" end
    a,b=s:match("^You have too many gem groups allocated%. Max allowed is (%d+)%. You have (%d+) non%-item/non%-granted gem groups allocated%.$")
    if a then return "技能组超限：当前 "..b.." 组，上限 "..a.." 组（不含物品或其他来源授予的技能）。" end
    a=s:match("^(%d+) Warnings?$")
    if a then return a.." 条警告" end
    if s:find("%d") then
        local t=stat(s)
        if t then return t end
    end
    local sort=s:match("^Sort by (.+)$")
    if sort then
        local sub=sort:match("^Minion (.+)$")
        if sub and atom(sub) then return "按召唤物"..atom(sub).."排序" end
        if atom(sort) then return "按"..atom(sort).."排序" end
    end
    local pet=s:match("^Minion (.+)$")
    if pet and atom(pet) then return "召唤物"..atom(pet) end
    local exact=look(s)
    if exact then return exact end
    a,b=s:match("^(.-)(%s*%b())$")
    if a and a~="" and atom(a) then return atom(a)..b end
    a,b=s:match("^(.-)(%s+%d+[%d%.,/%% +%-]*)$")
    if a and atom(a) then return atom(a)..b end
    a,b=s:match("^([%+%-]?[%d%.]+%%?%s+)(.+)$")
    if a and atom(b) then return a..atom(b) end
    a,b=s:match("^(.-)(%.%.%.)$")
    if a and atom(a) then return atom(a)..b end
    a,b=s:match("^(%w+)(%s+[IVX]+)$")
    if a and atom(a) then return atom(a)..b end
    a,b=s:match("^(.-)(%s*[%*%+])$")
    if a and atom(a) then return atom(a)..b end
    a,b=s:match("^(.-)(%s*%[%d+%])$")
    if a and atom(a) then return atom(a)..b end
    if s:find(", ",1,true) and not s:find("%d,%d") then
        return (s:gsub("[^,]+",function(entry)
            local l,v,r=entry:match("^(%s*)(.-)(%s*)$")
            local n,t=v:match("^(%d+ )(.+)$")
            return l..(atom(v) or (n and atom(t) and n..atom(t)) or v)..r
        end))
    end
    return s
end
local function segment(s)
    if not s:find("%a") then return s end
    local l,v,r=s:match("^(%s*)(.-)(%s*)$")
    if hot[v] then return l..hot[v]..r end
    if v:find(":",1,true) then
        local tagged=rules.dynamic(v,atom)
        if tagged then return l..tagged..r end
    end
    if v:find(":",1,true) and not v:find("://",1,true) then
        local e=look(v)
        if e then return l..e..r end
        local left,sep,right=v:match("^(.-)(:%s*)(.*)$")
        if left then
            local part=atom(left) or atom(left..":")
            if part then
                part=part:gsub("[:%s]+$",""):gsub("：$","")
                return l..part..sep..(left=="Current build" and (atom(right) or right) or phrase(right))..r
            end
        end
    end
    return l..phrase(v)..r
end
local function line(s)
    if not s:find("^",1,true) then return segment(s) end
    -- Static option labels often color only one noun. Match their full
    -- sentence first, retaining the foreground and final color state.
    local stripped=s:gsub("%^x%x%x%x%x%x%x",""):gsub("%^%d","")
    local clean=stripped:match("^%s*(.-)%s*$")
    if #clean>0 and s:match(".+%^") then
        local key=clean:gsub(":$","")
        local translated=look(clean) or look(key) or rules.numeric(clean)
        if translated then
            local prefix=s:match("^%^x%x%x%x%x%x%x") or s:match("^%^%d") or ""
            local last=""
            for esc in s:gmatch("%^x%x%x%x%x%x%x") do last=esc end
            if s:match("%^%d[^%^]*$") then last=s:match("(%^%d)[^%^]*$") end
            local suffix=clean:sub(-1)==":" and not translated:match(":$") and not translated:match("：$") and ":" or ""
            return prefix..translated..last..suffix
        end
    end
    local out,pos={},1
    while pos<=#s do
        local i,j=s:find("%^x%x%x%x%x%x%x",pos)
        local k,t=s:find("%^%d",pos)
        if k and (not i or k<i) then i,j=k,t end
        if not i then out[#out+1]=segment(s:sub(pos)) break end
        if i>pos then out[#out+1]=segment(s:sub(pos,i-1)) end
        out[#out+1]=s:sub(i,j)
        pos=j+1
    end
    return table.concat(out)
end
local count,cache=0,{}
local bound=false
local function applyWords(words)
    -- A patch replaces only the previous overrides. Never mutate the base
    -- vocabulary or re-install the global draw hooks.
    hot, hotFolded = words, {}
    for k,v in pairs(hot) do
        local key=k:lower()
        if hotFolded[key]==nil then hotFolded[key]=v
        elseif hotFolded[key]~=v then hotFolded[key]=false end
    end
    cache,count={},0
    zh.generation=zh.generation+1
    if main and main.zhOriginalTitle then main:SetWindowTitleSubtext(main.zhOriginalTitle) end
end
local function translatedBlock(s)
    local prefix=s:match("^%^x%x%x%x%x%x%x") or s:match("^%^%d") or ""
    local plain=s:gsub("%^x%x%x%x%x%x%x",""):gsub("%^%d",""):match("^%s*(.-)%s*$")
    local override=hot[(plain:gsub("%s+", " "))]
    if override then return prefix..override end
    if dict[s] then return dict[s] end
    local full=dict[plain] or dict[(plain:gsub("%s+", " "))] or dict[(plain:gsub("[ 	]+"," "))]
    if full then return prefix..full end
    return (s:gsub("[^\n]+",line))
end
function zh.translate(s)
    if type(s)~="string" or #s==0 or #s>2048 then return s end
    if not bound and rules.bindDescriptions(dict) then bound=true cache={} count=0 end
    if cache[s] then return cache[s] end
    if not s:find("%a") or s:find("https?://") then return s end
    local r
    if s:find("\n",1,true) then r=translatedBlock(s) else r=line(s) end
    if r~=s and hasZH(r) then
        r=r:gsub("%[[^%[%]|]+|([^%[%]|]+)%]","%1"):gsub("公尺","米")
    end
    if count>=12500 then cache={} count=0 end
    count=count+1 cache[s]=r
    return r
end
function zh.wrapped(s,height,width)
    if zh.active then
        local translated=zh.translate(s)
        if hasZH(translated) then
            return rules.wrap(translated,height,width,zh.originalWidth)
        end
    end
end
function zh.search(s,needle)
    if hasZH(needle) then return zh.translate(s):lower() end
    return s:lower()
end
function zh.matchesGem(name,input)
    return name:lower()==input:lower() or (hasZH(input) and zh.translate(name):lower()==input:lower())
end
function zh.gemMatch(name,pattern)
    return (" "..name:lower()):match(pattern) or (hasZH(pattern) and (" "..zh.translate(name)):match(pattern))
end
function zh.originalDraw(x,y,align,h,font,text,...)
    if hasZH(text) then return render.draw(x,y,align,h,font,text,...) end
    return nativeDraw(x,y,align,h,font,text,...)
end
function zh.originalWidth(h,font,text,...)
    if hasZH(text) then return render.width(h,font,text,...) end
    return nativeWidth(h,font,text,...)
end
function DrawString(x,y,align,h,font,text,...)
    -- The native name field starts at x=94, independently of label width.
    if zh.active and type(text)=="string" and text:sub(1,16)=="Current build:  " and align=="LEFT" then
        zh.originalDraw(x,y,align,h,font,"当前流派：")
        return zh.originalDraw(x+94,y,align,h,font,text:sub(17),...)
    end
    if zh.active then text=zh.translate(text) end
    return zh.originalDraw(x,y,align,h,font,text,...)
end
function DrawStringWidth(h,font,text,...)
    if zh.active then text=zh.translate(text) end
    return zh.originalWidth(h,font,text,...)
end
function DrawStringCursorIndex(h,font,text,x,y,...)
    if hasZH(text) then return render.cursor(h,font,text,x,y,...) end
    return nativeCursor(h,font,text,x,y,...)
end
function zh.button(centerX,y,h,maxWidth,label)
    if zh.active then label=zh.translate(label) end
    if hasZH(label) then
        local w=render.width(h,"VAR",label)
        local size=w>maxWidth and math.max(9,math.floor(h*maxWidth/w)) or h
        render.draw(centerX,y+math.floor((h-size)/2),"CENTER_X",size,"VAR",label)
    else nativeDraw(centerX,y,"CENTER_X",h,"VAR",label) end
end
function zh.init(path)
    if path then
        zh.path=path.."PoB2-language.txt"
        local f=io.open(zh.path,"r")
        if f then zh.active=f:read("*l")~="en" f:close() end
    end
    zh.updates=LoadModule("ZhCN/WordUpdate").new(path,render.hasGlyph,applyWords)
end
function zh.switch()
    zh.active=not zh.active
    if main and main.zhOriginalTitle then main:SetWindowTitleSubtext(main.zhOriginalTitle) end
    if zh.path then
        local f=io.open(zh.path,"w")
        if f then f:write(zh.active and "zh-CN" or "en") f:close() end
    end
end
function zh.label()
    return zh.active and "English  [F7]" or "简体中文  [F7]"
end
return zh
