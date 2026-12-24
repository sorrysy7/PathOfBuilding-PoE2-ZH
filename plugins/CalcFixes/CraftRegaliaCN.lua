-- Exact aliases for a Morior Invictus import. Do not use as a generic item
-- translator. Translate descriptions, never manufacture a socket or stat.
local CN={}
local names={
    ["不败亡者"]="Morior Invictus", ["无生之辱"]="Morior Invictus",
    ["宏伟华服"]="Grand Regalia", ["恢弘盛装"]="Grand Regalia",
    ["符锻宏伟华服"]="Runeforged Grand Regalia", ["符炼宏伟华服"]="Runemastered Grand Regalia",
    ["佳华尼的灵核"]="Soul Core of Jiquani", ["佳华尼灵核"]="Soul Core of Jiquani",
    ["特克罗的凝视"]="Tecrod's Gaze", ["特克罗凝视"]="Tecrod's Gaze",
    ["完美身躯符文"]="Perfect Body Rune", ["身躯符文"]="Body Rune",
    ["次级身躯符文"]="Lesser Body Rune", ["高级身躯符文"]="Greater Body Rune",
    ["次级钢铁符文"]="Lesser Iron Rune", ["钢铁符文"]="Iron Rune",
    ["高级钢铁符文"]="Greater Iron Rune", ["完美钢铁符文"]="Perfect Iron Rune",
    ["品质"]="Quality",
}
local chars={
    ["敗"]="败", ["無"]="无", ["偉"]="伟", ["華"]="华", ["裝"]="装",
    ["鍛"]="锻", ["煉"]="炼", ["靈"]="灵", ["羅"]="罗", ["視"]="视",
    ["軀"]="躯", ["鋼"]="钢", ["鐵"]="铁", ["個"]="个", ["鑲"]="镶",
    ["對"]="对", ["擊"]="击", ["減"]="减", ["傷"]="伤", ["滿"]="满",
    ["暈"]="晕", ["門"]="门", ["檻"]="槛", ["屬"]="属", ["護"]="护",
    ["閃"]="闪", ["備"]="备", ["與"]="与", ["復"]="复", ["點"]="点",
    ["閾"]="阈", ["級"]="级", ["質"]="质",
}
local function normalize(s)
    return (s:gsub("%[[^%[%]|]+|([^%[%]]+)%]","%1"):gsub("%s+","")
        :gsub("[\224-\239][\128-\191][\128-\191]",chars):gsub("＋","+"):gsub("％","%%"))
end

function CN.title(s)
    if type(s)~="string" then return false end
    return s:match("^%s*Morior Invictus%s*$")~=nil or names[normalize(s)]=="Morior Invictus"
end

local flat={
    ["生命上限"]="maximum Life", ["最大生命"]="maximum Life",
    ["魔力上限"]="maximum Mana", ["最大魔力"]="maximum Mana",
    ["精魂"]="Spirit", ["所有属性"]="all Attributes", ["全属性"]="all Attributes",
    ["晕眩阈值"]="Stun Threshold", ["晕眩门槛"]="Stun Threshold",
    ["眩晕阈值"]="Stun Threshold",
}
local res={
    ["混沌抗性"]="Chaos Resistance",
    ["所有元素抗性"]="all Elemental Resistances", ["全元素抗性"]="all Elemental Resistances",
}
local prefixes={"每个镶嵌的插槽","每个已镶嵌的插槽","每个已填充插槽","每个已填充的插槽",
    "每镶嵌一个插槽","每填满1个插槽","每填满一个插槽"}
local function translate(s)
    local per=false
    for _,prefix in ipairs(prefixes) do
        if s:sub(1,#prefix)==prefix then
            s=s:sub(#prefix+1):gsub("^，",""):gsub("^,",""):gsub("^使","")
            per=true
            break
        end
    end
    s=s:gsub("、",""):gsub("，",""):gsub(",",""):gsub("与","和"):gsub("闪备","闪避")
    local n=s:match("^增加(%d+)%%护甲闪避和能量护盾$") or s:match("^护甲闪避和能量护盾提高(%d+)%%$")
    if not per then
        if n then return n.."% increased Armour, Evasion and Energy Shield" end
        return
    end
    local key,v=s:match("^(.+)%+(%d+)$")
    if flat[key] then return "+"..v.." to "..flat[key].." per Socket filled" end
    key,v=s:match("^(.+)%+(%d+)%%$")
    if res[key] then return "+"..v.."% to "..res[key].." per Socket filled" end
    n=s:match("^每秒再生(%d+)生命$") or s:match("^每秒具有(%d+)生命回复$")
        or s:match("^每秒生命回复提高(%d+)点$") or s:match("^每秒恢复(%d+)生命$")
        or s:match("^每秒生命回复%+(%d+)$")
    if n then return n.." Life Regeneration per second per Socket filled" end
    n=s:match("^对你的击中的暴击伤害加成降低(%d+)%%$") or s:match("^对你的击中减少(%d+)%%暴击伤害加成$")
    if n then return "Hits against you have "..n.."% reduced Critical Damage Bonus per Socket filled" end
    s=s:gsub("全域","全局")
    n=s:match("^增加(%d+)%%全局护甲闪避和能量护盾$") or s:match("^全局护甲闪避和能量护盾提高(%d+)%%$")
    if n then return n.."% increased Global Armour, Evasion and Energy Shield per Socket filled" end
end

function CN.line(s)
    if type(s)~="string" or #s>2048 or not s:find("[\128-\255]") then return s end
    local text=normalize(s)
    return names[text] or translate(text) or s
end
-- Only called on runeMods or {rune} lines. Other rolls with the same
-- wording must not be promoted to standalone modifiers on the chest.
function CN.rune(s)
    if type(s)~="string" or #s>2048 or not s:find("[\128-\255]") then return s end
    local text=normalize(s):gsub("：",":")
    local prefix=""
    if text:match("^羁绊:") then
        text=text:gsub("^羁绊:","")
        prefix="Bonded: "
    end
    local n=text:match("^%+(%d+)生命上限$")
    if n then return prefix.."+"..n.." to maximum Life" end
    n=text:match("^%+(%d+)魔力上限$")
    if n then return prefix.."+"..n.." to maximum Mana" end
    n=text:match("^生命上限提高(%d+)%%$")
    if n then return prefix..n.."% increased maximum Life" end
    n=text:match("^生命每秒再生(%d+%.?%d*)%%$")
    if n then return prefix.."Regenerate "..n.."% of maximum Life per second" end
    return CN.line(s)
end
return CN
