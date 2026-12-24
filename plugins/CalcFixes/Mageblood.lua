-- PoB2 0.28.0 already applies all fourteen legacies, including duplicates.
-- Keep legacy rolls in native English item text. The only extra combat
-- modifier is the same conditional ground flag used by the native parser.
local M={}
local function L(zh,en) return ZhCN.active and zh or en end
local function isBelt(item)
    return item and item.title=="Mageblood" and item.baseName=="Utility Belt"
        and (item.rarity=="UNIQUE" or item.rarity=="RELIC")
end

-- Key by the English internal name. The original stat lookup, not the
-- display order of the unique's variants, determines numeric import IDs.
local names={
    Amethyst={"紫晶","紫晶","混沌抗性"}, Basalt={"玄武岩","堅岩","护甲提高"},
    Bismuth={"灰岩","灰岩","全元素抗性"}, Diamond={"钻石","寶鑽","暴击几率"},
    Gold={"黄金","黃金","物品稀有度"}, Granite={"坚岩","石化","基础护甲"},
    Jade={"青玉","翠玉","基础闪避值"}, Quicksilver={"水银","水銀","移动速度"},
    Ruby={"红玉","紅玉","火焰抗性和上限"}, Sapphire={"蓝玉","藍玉","冰霜抗性和上限"},
    Silver={"白银","真銀","技能速度"}, Stibnite={"黑锑","迷霧","闪避值提高"},
    Sulphur={"硫磺","硫磺","伤害和静止奉献地面"}, Topaz={"黄玉","黃玉","闪电抗性和上限"},
}
local titles={Mageblood=true,["法师之血"]=true,["魔血"]=true}
local bases={["Utility Belt"]=true,["万用腰带"]=true,["实用腰带"]=true,["實用腰帶"]=true}
local labels={Mageblood="法师之血",["Mageblood, Utility Belt"]="法师之血, 万用腰带"}
local aliases={
    ["物品类别: 腰带"]="Item Class: Belts",["稀有度: 传奇"]="Rarity: UNIQUE",
    ["稀有度: 傳奇"]="Rarity: UNIQUE",["已腐化"]="Corrupted",["已汙染"]="Corrupted",
}
local effect="All Mage's Legacies have %s%% increased effect per duplicate Mage's Legacy you have"
for key,entry in pairs(names) do
    local en="Legacy of "..key
    labels[en]=entry[1].."遗产 · "..entry[3]
    labels["Variant: "..en]="第一条遗产："..entry[1]
    aliases[entry[1].."遗产"]=en
    aliases[entry[1].."继承"]=en
    aliases[entry[2].."之遺"]=en
end

local function normalize(line)
    local plain=line:gsub("%[[^%]|]+|([^%]]+)%]","%1"):gsub("%[([^%]]+)%]","%1")
        :gsub("：",": "):gsub("％","%%"):gsub("—","-"):gsub("’","'"):gsub("%s+"," ")
        :match("^%s*(.-)%s*$")
    if titles[plain] then return "Mageblood" end
    if bases[plain] then return "Utility Belt" end
    if aliases[plain] then return aliases[plain] end
    local id=plain:match("^Legacy of (%d+)$")
    if id then
        local key=data.statLookups.mages_legacy_index[tonumber(id)]
        if names[key] then return "Legacy of "..key end
    end
    if labels[plain] then return plain end
    -- Some exports keep the English item header and roll percentage,
    -- but use e.g. "水银 继承". Match only complete known legacy names.
    local s=plain:gsub(" ",""):gsub("　",""):gsub("\194\160",""):gsub("，",",")
    if aliases[s] then return aliases[s] end
    local roll=s:match("^你每拥有一个重复的法师遗产,所有法师遗产效果提高([%d()%-]+)%%$")
        or s:match("^你每擁有一個重複的魔遺,即增加([%d()%-]+)%%所有魔遺效果$")
    if roll then return effect:format(roll) end
    local n=s:match("^([%d.]+)%%的药剂回复量立即生效$") or s:match("^([%d.]+)%%的藥劑回復立即生效$")
    if n then return n.."% of Flask Recovery applied Instantly" end
    n=s:match("^具有([%d()%-]+)个咒符位$") or s:match("^有([%d()%-]+)個護符欄位$")
    if n then return "Has "..n.." Charm Slot" end
    n=s:match("^物品等级:(%d+)$") or s:match("^物品等級:(%d+)$")
    if n then return "Item Level: "..n end
    return line
end
local function modLine(line)
    local prefix,rest=line:match("^(%s*{.-})([^{}]+)$")
    if prefix then return prefix..normalize(rest) end
    local variant=line:match("^%s*Variant: (.+)$")
    if variant then return "Variant: "..normalize(variant) end
    return normalize(line)
end
function M.raw(raw)
    if not raw or #raw>131072 then return raw end
    local head=raw:sub(1,512)
    if not (head:find("Mageblood",1,true) or head:find("法师之血",1,true) or head:find("魔血",1,true)) then return raw end
    if not raw:find("[\128-\255]") and not raw:find("Legacy of %d") then return raw end
    for a,b in head:gmatch("([^\r\n]+)[\r\n]+()") do
        if titles[a:match("^%s*(.-)%s*$")] then
            local base=head:sub(b):match("^%s*([^\n\r]-)%s*[\r\n]")
            if bases[base] then return (raw:gsub("[^\n\r]+",modLine)) end
        end
    end
    return raw
end

function M.import(input)
    if not input or not titles[input.name] then return input end
    local base=input.typeLine and input.typeLine~="" and input.typeLine or input.baseType
    if not bases[base] then return input end
    local d=copyTable(input)
    d.name,d.typeLine,d.baseType="Mageblood","Utility Belt","Utility Belt"
    d.frameType=tonumber(d.frameType) or tonumber(d.frameTypeId) or 3
    d.ilvl=tonumber(d.ilvl) or 0
    for _,key in ipairs({"implicitMods","explicitMods"}) do
        -- Unknown affix IDs with a numeric roll make the importer fall
        -- back to description text for the whole item. Exports with only
        -- stats then lose even the legacies that the engine can describe.
        -- Recreate an absent group only. Native import selects ONE source.
        local group=d.mods and d.mods[key:gsub("Mods$","")]
        if group and #(d[key] or {})==0 then
            d[key]={}
            for _,mod in ipairs(group) do
                if type(mod.stats)=="table" then
                    for _,line in ipairs(data.describeStats(copyTable(mod.stats),"stat_descriptions")) do
                        table.insert(d[key],line)
                    end
                end
            end
        end
        for i,row in ipairs(d[key] or {}) do
            if type(row)=="table" and type(row.description)=="string" then
                row.description=row.description:gsub("[^\n\r]+",modLine)
            elseif type(row)=="string" then
                d[key][i]=row:gsub("[^\n\r]+",modLine)
            end
        end
    end
    return d
end

-- Character exports contain four literal lines rather than variant metadata.
-- Give the editor a separate, native variant copy, never rewrite the saved
-- item on sight. Skip partial, disabled, tagged and already variant rolls.
local function editable(item)
    if not isBelt(item) or item.variantList or item.versionList then return item end
    local ref=main.uniqueDB.list["Mageblood, Utility Belt"]
    if not ref or not ref.allowDuplicateVariants or not ref.variantList then return item end
    local index={}
    for i,name in ipairs(ref.variantList) do index[name]=i end
    local picks={}
    for _,line in ipairs(item.explicitModLines) do
        if index[line.line] then
            if line.disabled or line.variantList or line.custom or line.mutated or line.fractured or line.crafted then return item end
            picks[#picks+1]=index[line.line]
        elseif line.line:find("Legacy of",1,true) then return item end
    end
    if #picks~=4 then return item end
    local draft=new("Item"):Item(item:BuildRaw())
    local keep={}
    for _,line in ipairs(draft.explicitModLines) do
        if not index[line.line] then keep[#keep+1]=line end
    end
    if #draft.explicitModLines-#keep~=4 then return item end
    draft.variantList=copyTable(ref.variantList)
    draft.allowDuplicateVariants=true
    draft.hasAltVariant,draft.hasAltVariant2,draft.hasAltVariant3=true,true,true
    draft.variant,draft.variantAlt,draft.variantAlt2,draft.variantAlt3=unpack(picks)
    for i,line in ipairs(draft.variantList) do keep[#keep+1]={line=line,variantList={[i]=true}} end
    draft.explicitModLines=keep
    draft.id=item.id
    draft:BuildAndParseRaw()
    return draft
end

-- Only show final contributions for the actual equipped instance. Read
-- the engine's already rounded numbers. Never run a second calculator.
local displayStats={
    {"ChaosResist","BASE","混沌抗性"},{"Armour","INC","护甲"},{"ElementalResist","BASE","全元素抗性"},
    {"CritChance","INC","暴击几率"},{"LootRarity","INC","物品稀有度"},{"Armour","BASE","护甲",true},
    {"Evasion","BASE","闪避值",true},{"MovementSpeed","INC","移动速度"},
    {"FireResist","BASE","火抗"},{"FireResistMax","BASE","火抗上限"},{"ColdResist","BASE","冰抗"},
    {"ColdResistMax","BASE","冰抗上限"},{"Speed","INC","技能速度"},{"Evasion","INC","闪避值"},
    {"Damage","INC","伤害"},{"LightningResist","BASE","闪电抗性"},{"LightningResistMax","BASE","闪电抗性上限"},
}
local function appendStats(lines,item,env)
    if not env or not env.player.itemList or env.player.itemList.Belt~=item then return end
    local parts={}
    for _,spec in ipairs(displayStats) do
        for _,mod in ipairs(env.modDB.mods[spec[1]] or {}) do
            if mod.type==spec[2] and mod.source=="Mageblood" then
                parts[#parts+1]=L(spec[3],spec[1])..(" %+g"):format(mod.value)..(spec[4] and "" or "%")
            end
        end
    end
    for i=1,#parts,2 do
        lines[#lines+1]=table.concat(parts,"    ",i,math.min(#parts,i+1))
    end
end

function M.describe(item,env)
    local n,duplicates,roll,sulphur=0,0,nil,false
    local seen={}
    for _,mod in ipairs(item.modList or {}) do
        local key=mod.name:match("^LegacyOf(%a+)$")
        if names[key] then
            n=n+mod.value
            duplicates=duplicates+mod.value-(seen[key] and 0 or 1)
            seen[key]=true
            if key=="Sulphur" then sulphur=true end
        elseif mod.name=="MagesLegacyEffect" then roll=(roll or 0)+mod.value end
    end
    local header=L("遗产 %d/4    重复 %d 条    ","Legacies %d/4    Duplicates %d    "):format(n,duplicates)
    local bonus=duplicates>0 and not roll and L("未识别重复增效词缀","Missing effect per duplicate")
        or L("所有遗产效果 +%g%%","All effects +%g%%"):format(duplicates*(roll or 0))
    local lines={header..bonus}
    if n~=4 then
        lines[2]=L("仅计已识别且启用的遗产。请核对物品文本。","Only recognized, enabled rolls count. Check the item text.")
    else
        lines[2]=L("双击物品，分别选择四条遗产。同种只生效一次。","Double-click to edit four rolls. Each distinct bonus applies once.")
    end
    appendStats(lines,item,env)
    if sulphur then
        lines[#lines+1]=L("硫磺的伤害常驻。配置中填静止时长并取消移动，可计奉献地面。",
                          "Sulphur always grants damage. Set stationary time > 0 and disable moving for ground.")
    end
    return lines
end

-- Crafting can wrap the same constructors and capture these methods on
-- individual tabs. Install one forwarding layer per app, gated at runtime,
-- so toggling either plugin in any order never stacks or revives a hook.
local function bridge(app)
    if app.zhMagebloodBridge then return app.zhMagebloodBridge end
    for _,name in ipairs({"Item","ImportTab","ItemsTab"}) do
        if not common.classes[name] then new(name) end
    end
    local items,importer,tab=common.classes.Item,common.classes.ImportTab,common.classes.ItemsTab
    local construct,parse,import=items.Item,items.ParseRaw,importer.ImportItem
    local show,tip=tab.SetDisplayItem,tab.AddItemTooltip
    local state={}
    app.zhMagebloodBridge=state
    function items:Item(raw,...)
        -- sanitiseText destroys Chinese bytes before ParseRaw is called.
        if state.enabled and raw and raw:find("[\128-\255]") then raw=M.raw(raw) end
        return construct(self,raw,...)
    end
    function items:ParseRaw(raw,...)
        if state.enabled then raw=M.raw(raw) end
        return parse(self,raw,...)
    end
    function importer:ImportItem(input,...)
        return import(self,state.enabled and M.import(input) or input,...)
    end
    function tab:SetDisplayItem(item,...)
        return show(self,state.enabled and editable(item) or item,...)
    end
    function tab:AddItemTooltip(tooltip,item,...)
        local result=tip(self,tooltip,item,...)
        if state.enabled and isBelt(item) then
            tooltip:AddSeparator(10)
            local env=self.build and self.build.calcsTab and self.build.calcsTab.mainEnv
            for i,line in ipairs(M.describe(item,env)) do
                tooltip:AddLine(14,(i==1 and "^xE5C484" or "^8")..line)
            end
        end
        return result
    end
    return state
end

local function translate(original,s)
    if type(s)=="string" and (s:find("Mageblood",1,true) or s:find("Legacy of ",1,true) or s:find("Mage's Legacies",1,true)) then
        local clean=StripEscapes(s)
        local label=labels[clean]
        if not label then
            local roll=clean:match("^All Mage's Legacies have ([%d()%-]+)%% increased effect per duplicate Mage's Legacy you have$")
            if roll then label="每条重复遗产使所有法师遗产效果提高 "..roll.."%" end
        end
        if label then return (s:match("^%^x%x%x%x%x%x%x") or s:match("^%^%d") or "")..label end
    end
    return original(s)
end

function M.verified(version)
    if version~="0.28.0" then return false end
    local f=io.open("Modules/CalcPerform.lua","rb")
    if not f then return false end
    local bytes=f:read("*a")
    f:close()
    return bytes and require("sha2").sha256(bytes)=="f03cd18004c08558001acf803d16c80b5f5884f12630803e1cf41d51b2acb210"
end

-- 0.28.0 computes both rarity outputs before applying the Gold legacy.
-- Re-read the final mod store with the native formulas, including any
-- other INC/MORE modifiers. Never write another LootRarity modifier.
local function finishGold(env,...)
    local db,out=env.modDB,env.player.output
    for _,mod in ipairs(db.mods.LootRarity or {}) do
        if mod.source=="Mageblood" and mod.type=="INC" then
            out.EffectiveLootRarityMod=calcLib.mod(db,nil,"LootRarity")
            local magic=db:Sum("INC",nil,"LootRarityMagicEnemies")
            out.LootRarityMagicEnemies=magic>0 and magic+db:Sum("INC",nil,"LootRarity") or 0
            break
        end
    end
    return ...
end

function M.install(app,manager)
    if not M.verified(manager.engine) then return end
    local calcs=require("Modules.CalcBase")
    require("Modules.CalcPerform")
    local state=bridge(app)
    if state.session then return state.session end
    state.enabled=true
    local perform,original=calcs.perform,ZhCN.translate
    local function translated(s) return translate(original,s) end
    local function evaluate(env,...)
        local db=env.modDB
        if state.enabled and (db.mods.LegacyOfSulphur or db.mods.LegacyOfGold)
            and isBelt(env.player.itemList and env.player.itemList.Belt) and db:Flag(nil,"MagebloodEquipped") then
            if db.mods.LegacyOfSulphur and db:Sum("BASE",nil,"LegacyOfSulphur")>0 then
                -- Native CalcPerform applies the ground exactly once, even
                -- when another source or the configuration also grants it.
                db:NewMod("Condition:OnConsecratedGround","FLAG",true,"Mageblood",
                    {type="Condition",var="Stationary"},{type="Condition",var="Moving",neg=true})
            end
            if db.mods.LegacyOfGold then return finishGold(env,perform(env,...)) end
        end
        return perform(env,...)
    end
    calcs.perform,ZhCN.translate=evaluate,translated
    ZhCN.generation=ZhCN.generation+1
    local session={}
    state.session=session
    function session:shutdown()
        if state.session~=self then return end
        state.session=nil
        state.enabled=false
        if calcs.perform==evaluate then calcs.perform=perform end
        if ZhCN.translate==translated then ZhCN.translate=original end
        ZhCN.generation=ZhCN.generation+1
    end
    return session
end
return M
