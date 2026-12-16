-- Display-only patterns for comparison rows, socketed skills and item stats.
-- Never convert numbers to floats or touch text in the saved model.
local extra = LoadModule("ZhCN/Additional")
local rules = { words = extra.words }
function rules.bindDescriptions(dict)
    if not data or not data.skills then return false end
    for id, translation in pairs(extra.descriptions) do
        local skill = data.skills[id]
        if skill and skill.description then
            local desc=skill.description
            dict[desc]=translation
            dict[desc:match("^%s*(.-)%s*$")]=translation
        end
    end
    return true
end

function rules.numeric(s)
    if #s > 700 or s:find("@", 1, true) then return end
    local numbers = {}
    local key = s:gsub("[+-]?%d[%d,]*%.?%d*",function(value)
        local raw, tail = value:match("^(.-)([.,]*)$")
        numbers[#numbers+1] = raw
        return "@"..tail
    end)
    local text = extra.patterns[key]
    if text then
        return (text:gsub("@(%d)",function(i) return numbers[tonumber(i)] end))
    end
end

local weapons = {
    ["One Handed Weapons"]="单手武器", ["Two Handed Weapons"]="双手武器",
    ["One Handed Melee Weapons"]="单手近战武器",["Two Handed Melee Weapons"]="双手近战武器",
    Swords="剑", Axes="斧", Maces="锤", Daggers="匕首", Claws="爪", Spears="长矛",
    Quarterstaves="长杖", Bows="弓", Crossbows="弩", Shields="盾牌", Staves="法杖",
}
local function numberedSlot(s,atom)
    local base,n=s:match("^(.-) (%d+)$")
    if base and atom(base) then return atom(base).." "..n end
    return atom(s)
end
function rules.dynamic(s,atom)
    local variant,count=s:match("^Variant: (.-) %((%d+) variants%)$")
    if variant then return "版本 "..(atom(variant) or variant).."（共 "..count.." 种）" end
    local specificOption=s:match("^This option is specific to '(.-)'%.$")
    if specificOption then return "此选项仅适用于“"..(atom(specificOption) or specificOption).."”。" end
    local slot=s:match("^Removing this item from (.+) will give you:$")
    if slot then return "从"..(numberedSlot(slot,atom) or slot).."卸下此物品后的变化：" end
    slot=s:match("^Equipping this item in (.+) will give you:$")
    if slot then return "在"..(numberedSlot(slot,atom) or slot).."装备此物品后的变化：" end
    local x,y=s:match("^(.-) Rune (%d+):$")
    if x then return (x=="Body" and "胸甲" or atom(x) or x).."符文 "..y.."：" end
    local current=s:match("^%(replacing (.+)%)$")
    if current then
        local name,base=current:match("^(.-), (.+)$")
        return "（替换 "..(name and ((atom(name) or name).."，"..(atom(base) or base)) or atom(current) or current).."）"
    end
    local inside=s:match("^%[(.-) per point%]$")
    if inside then return "[每点 "..inside.."]" end
    inside=s:match("^%((.-)%)$")
    if inside and atom(s) then return atom(s) end
    if inside and atom(inside) then return "("..atom(inside)..")" end
    if not s:find("%d") then return end
    local specific=rules.numeric(s)
    if specific then return specific end
    local a,b,c=s:match("^([+-]?%d[%d,.]*%%?s?) (.-)( %([+-]?[%d,.]+%%%))$")
    if not a then a,b=s:match("^([+-]?%d[%d,.]*%%?s?) (.+)$") end
    if a and atom(b) then return a.." "..atom(b)..(c or "") end
    local n,kind=s:match("^([%+%-]?[%d.]+) metres? to Melee Strike Range with (.+)$")
    if n and weapons[kind] then return "使用"..weapons[kind].."时近战打击范围 "..n.." 米" end
    local amount,stat,gear=s:match("^([+-]?[%d.]+%%?) to (.-) with (.+)$")
    if amount and atom(stat) and weapons[gear] then return "使用"..weapons[gear].."时"..atom(stat).." "..amount end
    local num,verb,subject,scope=s:match("^([%d.]+%%) (%a+) (.-) with (.+)$")
    local v=({increased="提高",reduced="降低",more="额外提高",less="额外降低"})[verb]
    if v and weapons[scope] and atom(subject) then return "使用"..weapons[scope].."时"..atom(subject)..v.." "..num end
    local qty,unit=s:match("^([%d,.]+) (.+) per second$")
    if qty and atom(unit) then return "每秒 "..qty.." "..atom(unit) end
end

-- Word wrapping in English can cut a translatable sentence in half. Split
-- translated text at glyph boundaries and keep colour escapes indivisible.
function rules.wrap(text,height,width,measure)
    local result={}
    for row in (text.."\n"):gmatch("([^\n]*)\n") do
        local line,cur,pos,continued="",0,1,false
        while pos<=#row do
            local piece=row:match("^%^x%x%x%x%x%x%x",pos) or row:match("^%^%d",pos)
            local step=0
            if not piece then
                piece=row:match("^[\194-\244][\128-\191]*",pos)
                    or row:match("^[%a%d%+%-%.,/%%]+",pos) or row:sub(pos,pos)
                step=measure(height,"VAR",piece)
                if cur>0 and cur+step>width then
                    result[#result+1]=line:gsub("%s+$","")
                    line,cur,continued="",0,true
                end
            end
            pos=pos+#piece
            if not continued or cur>0 or not piece:match("^%s+$") then
                line,cur=line..piece,cur+step
            end
        end
        result[#result+1]=line
    end
    return result
end
return rules
