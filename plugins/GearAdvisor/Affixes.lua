-- Plan a fresh rare on the selected base. No mutation of the equipped item,
-- no arbitrary custom modifiers, and no assumption that individual gains add.
local Engine = LoadModule("Adapter/GearAdvisor/Engine")
local Affixes = {}
local side = { Prefix="prefixes", Suffix="suffixes" }
local roll = 0.5

local function L(zh,en)
    return ZhCN and ZhCN.active == false and en or zh
end

local function finite(n)
    return type(n)=="number" and math.abs(n)<math.huge
end

local function delta(start,finish)
    if finite(start) and start>0 and finite(finish) then
        local value=(finish-start)*100/start
        if finite(value) then return value end
    end
end

-- Assemble only the normal base implicits. Unique lines, corruptions, crafted
-- affixes and socketed augments are not transferable to a new rare.
local function makeBase(original,level)
    local b=original.base
    local raw={"Rarity: RARE","Advisor Upgrade",b.name,"Base Type Id: "..b.id,
        "Item Level: "..level,"Crafted: true"}
    if b.quality then raw[#raw+1]="Quality: "..math.min(original.quality or 0,b.quality) end
    local implicits={}
    for line in (b.implicit or ""):gmatch("[^\n]+") do implicits[#implicits+1]=line end
    raw[#raw+1]="Implicits: "..#implicits
    for _,line in ipairs(implicits) do raw[#raw+1]=line end
    local item=new("Item"):Item(table.concat(raw,"\n"))
    if not item.crafted or item.base~=b or not item.affixes then return end
    return item
end

-- Like ItemsTab:UpdateAffixControl, keep different stat series separate
-- even when their exclusion group is the same. Compare the highest tier in
-- each series the item and player levels permit, with a middle roll.
local function pool(item,level,playerLevel)
    local bySeries, list={},{}
    for id,mod in pairs(item.affixes) do
        if side[mod.type] and mod.group and mod.level<=level and math.floor(mod.level*0.8)<=playerLevel
            and item:GetModSpawnWeight(mod)>0 then
            local key=mod.type.."|"..mod.group.."|"..table.concat(mod.statOrder,",")
            local prev=bySeries[key]
            if not prev or mod.level>prev.mod.level or mod.level==prev.mod.level and id<prev.id then
                bySeries[key]={id=id,mod=mod,side=side[mod.type]}
            end
        end
    end
    for _,c in pairs(bySeries) do list[#list+1]=c end
    table.sort(list,function(a,b) return a.id<b.id end)
    return list
end

-- A newly chosen modifier can also invalidate an earlier one through tags.
local function legal(item,proposal)
    for i,c in ipairs(proposal) do
        local tags={}
        for j,other in ipairs(proposal) do
            if i~=j then
                if c.mod.group==other.mod.group then return false end
                for _,tag in ipairs(other.mod.tags or {}) do tags[tag]=true end
            end
        end
        if item:GetModSpawnWeight(c.mod,tags)<=0 then return false end
    end
    return true
end

local function craft(base,proposal)
    local trial=new("Item"):Item(base.raw)
    local count={prefixes=0,suffixes=0}
    for _,c in ipairs(proposal) do
        count[c.side]=count[c.side]+1
        trial[c.side][count[c.side]]={modId=c.id,range=roll}
    end
    trial:Craft()
    if trial.base~=base.base then return end
    for i=#proposal,1,-1 do
        local c=proposal[i]
        local affix=trial[c.side][count[c.side]]
        if not affix or affix.modId~=c.id then return end
        count[c.side]=count[c.side]-1
    end
    return trial
end

-- Some rolled lines in the upstream crafting pool have no dictionary entry.
-- Translate only their label here. Item:Craft always sees the raw mod ID.
local missing={
    ["#% increased Damage with Bow Skills"]="弓技能伤害提高 #%",
    ["#% increased bonuses gained from Shapeshifting forms"]="变形形态提供的加成提高 #%",
    ["#% chance for Spell Skills to fire 2 additional Projectiles"]="法术技能有 #% 几率额外发射 2 个投射物",
    ["+# to Level of all Mark Skills"]="所有印记技能等级 +#",
    ["+# metres to Dodge Roll distance"]="翻滚距离 +# 米",
    ["+#% of Armour also applies to Elemental Damage"]="#% 的护甲也适用于元素伤害",
    ["+#% Surpassing chance to Pierce a target"]="穿透目标的超额几率 +#%",
    ["Loads an additional bolt"]="额外装填 1 发弩箭",
    ["+#% Surpassing chance to fire an additional Projectile"]="额外发射投射物的超额几率 +#%",
    ["#% increased Cast Speed during any Mana Flask Effect"]="魔力药剂生效时施法速度提高 #%",
    ["Minions have +#% to all Elemental Resistances"]="召唤生物全元素抗性 +#%",
    ["+#% to Fire and Chaos Resistances"]="火焰与混沌抗性 +#%",
    ["+#% to Cold and Chaos Resistances"]="冰霜与混沌抗性 +#%",
    ["+#% to Lightning and Chaos Resistances"]="闪电与混沌抗性 +#%",
    ["Allies in your Presence have +#% to all Elemental Resistances"]="你周围友军全元素抗性 +#%",
}
for kind,zh in pairs({Physical="物理",Fire="火焰",Cold="冰霜",Chaos="混沌"}) do
    missing["+#% to "..kind.." Damage over Time Multiplier"]=zh.."持续伤害加成 +#%"
end

local function caption(mod)
    local lines={}
    for i,line in ipairs(mod) do
        local text=itemLib.applyRange(line,roll)
        local translated=ZhCN and ZhCN.active and ZhCN.translate(text) or text
        if ZhCN and ZhCN.active and translated==text then
            local number="%d+%.?%d*"
            local key=text:gsub(number,"#",1)
            if missing[key] then translated=missing[key]:gsub("#",text:match(number) or "") end
        end
        lines[i]=translated
    end
    return table.concat(lines," / ")
end

-- Fix requirements lost when changing the item before pursuing raw numbers.
-- A pre-existing Spirit deficit is not counted twice, and the resistance
-- targets come from the live calculator rather than a fixed cap.
local function deficits(current,out)
    local gap={}
    for _,attr in ipairs({"Str","Dex","Int"}) do
        -- Do not spend the Squire's damage suffixes on every pre-existing
        -- Knight stat deficit. Repair any *new* shortfall caused by this swap.
        local prior=current.SquireActive and math.max(0,(current["Req"..attr] or 0)-(current[attr] or 0)) or 0
        gap[attr]=math.max(0,(out["Req"..attr] or 0)-(out[attr] or 0)-prior)
    end
    gap.Spirit=math.max(0,math.min(0,current.SpiritUnreserved or 0)-(out.SpiritUnreserved or 0))
    for _,elem in ipairs({"Fire","Cold","Lightning"}) do
        local k=elem.."Resist"
        gap[elem]=math.max(0,(current[k] or 0)-(out[k] or 0),
            (current["Missing"..k] or 0)==0 and (out["Missing"..k] or 0) or 0)
    end
    return gap
end

local gaps={{"Str","力量","Str"},{"Dex","敏捷","Dex"},{"Int","智慧","Int"},
    {"Spirit","精魂","Spirit"},{"Fire","火抗","Fire res"},{"Cold","冰抗","Cold res"},
    {"Lightning","电抗","Lightning res"}}

local function improvement(mode,current,previous,out)
    local repair,why=0,nil
    local before,after=deficits(current,previous),deficits(current,out)
    for _,spec in ipairs(gaps) do
        local a,b=before[spec[1]],after[spec[1]]
        if b>a then return end
        if b<a then
            repair=repair+(a-b)/a
            why=why or L("补"..spec[2],"Restore "..spec[3])
        end
    end
    local d=delta(Engine.damage(previous,current),Engine.damage(out,current)) or 0
    local e=delta(previous.TotalEHP,out.TotalEHP) or 0
    local score=mode=="damage" and d or mode=="defence" and e or (d+e)/2
    if repair==0 and (score<0 or score==0 and d+e<=0) then return end
    return {repair=repair,score=score,both=d+e,reason=why}
end

local function better(value,best)
    if not best then return true end
    if value.repair~=best.repair then return value.repair>best.repair end
    if value.score~=best.score then return value.score>best.score end
    return value.both>best.both
end

function Affixes.suggest(build,entry,mode,yieldProgress,targetLevel)
    local equipped=entry and entry.current
    local b=equipped and equipped.base
    if not b or b.hidden or b.tags.not_for_sale or b.flask or b.charm or b.type=="Jewel" then
        return nil,L("这个部位没有可用的稀有底材。","No craftable rare base for this slot.")
    end
    local level=targetLevel or equipped.itemLevel or 82
    if not finite(level) or level%1~=0 or level<1 or level>100 then
        return nil,L("物品等级无效。","Invalid item level.")
    end
    local ok,base=pcall(makeBase,equipped,level)
    if not ok or not base or not build.itemsTab:IsItemValidForSlot(base,entry.name) then
        return nil,L("无法为当前底材生成稀有装备。","This base cannot be previewed as a rare.")
    end
    local calc,current=build.calcsTab:GetMiscCalculator()
    local function evaluate(item)
        return calc({repSlotName=entry.name,repItem=item},false)
    end
    local valid,blank=pcall(evaluate,base)
    if not valid or not blank then return nil,L("无法计算空白底材。","Cannot evaluate the base item.") end
    local function usable(out)
        return not current.SquireActive or out.SquireActive and
            (not Engine.damage(current) or Engine.damage(out,current)~=nil)
    end
    if not usable(blank) then
        return nil,blank.SquireNote or L("该底材无法保留侍从。","The base cannot keep the Squire active.")
    end
    local list=pool(base,level,build.characterLevel or 100)
    local limits={}
    for _,name in pairs(side) do limits[name]=math.min(3,base[name].limit or base.affixLimit/2) end
    local result={baseName=b.name,itemLevel=level,assumedLevel=not (targetLevel or equipped.itemLevel),
        prefixes={},suffixes={},evaluations=0,skipped=0}
    local chosen,previous={},blank
    local total=(limits.prefixes+limits.suffixes)*#list
    local function simulate()
        local item=craft(base,chosen)
        if item then return item,evaluate(item) end
    end
    -- Forward selection. Re-score every remaining legal series after every
    -- choice to account for synergies, caps and flat vs increased modifiers.
    for step=1,limits.prefixes+limits.suffixes do
        local best
        for _,c in ipairs(list) do
            if #result[c.side]<limits[c.side] then
                chosen[step]=c
                if legal(base,chosen) then
                    local success,item,out=pcall(simulate)
                    result.evaluations=result.evaluations+1
                    if success and item and out and usable(out) then
                        if step==1 then
                            c.dps=delta(Engine.damage(blank,current),Engine.damage(out,current))
                            c.ehp=delta(blank.TotalEHP,out.TotalEHP)
                        end
                        local value=improvement(mode,current,previous,out)
                        if value and better(value,best) then
                            best=value
                            best.choice,best.item,best.out=c,item,out
                        end
                    else
                        result.skipped=result.skipped+1
                    end
                    if yieldProgress then yieldProgress(result.evaluations,total) end
                end
            end
        end
        if not best then break end
        local c=best.choice
        chosen[step],result.item,previous=c,best.item,best.out
        local reason=best.reason
        if not reason and (c.dps or 0)==0 and (c.ehp or 0)==0 then
            reason=L("组合生效","Synergy")
        end
        table.insert(result[c.side],{id=c.id,level=c.mod.level,text=caption(c.mod),reason=reason,dps=c.dps,ehp=c.ehp})
    end
    if not result.item then return nil,L("当前物等下未找到有效词缀。","No useful affixes at this item level.") end
    -- Craft serializes the base before applying local defence modifiers.
    -- Refresh the final preview's armour lines just as the item list will.
    if result.item.armourData then result.item.raw=result.item:BuildRaw() end
    local rows=Engine.evaluate(build,{key="rare-target",item=result.item,label=result.item.name},entry.name)
    for _,row in ipairs(rows) do
        if row.slot==entry.name then
            if row.skillConflict then return nil,row.skillConflict end
            result.comparison=row
            result.dps,result.ehp,result.blocked=row.dps,row.ehp,row.blocked
            if result.assumedLevel then result.note=L("物等未知，按 82 估算。","Unknown item level. Using 82.") end
            if yieldProgress then yieldProgress(total,total) end
            return result
        end
    end
    return nil,L("当前部位无法试穿该底材。","This slot cannot use the proposed item.")
end

return Affixes
