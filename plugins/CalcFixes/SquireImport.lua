-- An imported Squire owns its own six references. Never infer ownership from
-- a spare weapon, a monster companion or the Knight's active equipment.
local Plan=LoadModule("Adapter/CalcFixes/SquirePlan")
local Live=LoadModule("Adapter/CalcFixes/SquireLive")
local Owner=LoadModule("Adapter/CalcFixes/SquireOwner")
local json=require("dkjson")
local utf8=require("lua-utf8")
local M={}
local slots={Weapon=1,Offhand=2,Helm=3,BodyArmour=4,Gloves=5,Boots=6}

local function enabled()
    return main.pluginManager and main.pluginManager:enabled("squire-dps")
end

local function choice(build)
    local tab=build.itemsTab
    local found
    for _,id in ipairs(tab.itemSetOrderList) do
        local set=tab.itemSets[id]
        if set~=tab.activeItemSet and set.title=="Squire" then
            if found then return end -- ambiguous ownership
            found=set
        end
    end
    return found
end

local function focus(build)
    if not enabled() or Owner.native(build) then return end
    Live.resolve(build)
    local set=build.itemsTab.activeItemSet.weaponSet
    local best,score
    for index,group in ipairs(build.skillsTab.socketGroupList) do
        if group.enabled~=false and group["set"..set]~=false then
            local squire,attack
            for _,gem in ipairs(group.gemList or {}) do
                if gem.enabled~=false then
                    local id=gem.skillId or gem.gemData and gem.gemData.grantedEffectId
                    if id=="SquireCompanionPlayer" then squire=true end
                    if id=="WhirlingAssaultPlayer" then attack=true end
                end
            end
            local value=(attack and 2 or 0)+(build.mainSocketGroup==index and 1 or 0)
            if squire and (not best or value>score) then best,score=index,value end
        end
    end
    if best then
        build.mainSocketGroup=best
        build.buildFlag=true
        return true
    end
end

-- For code import only. Ordinary local opens must respect a manually
-- selected main skill, even when the build has a saved Squire plan.
function M.finish(build)
    local plan=Plan.load(build)
    if not plan or not enabled() then return end
    if not plan.gearSource and M.canKeep(build) then
        plan.gearSource="import"
        Plan.save(build,plan)
    end
    if not focus(build) then return end
    build.calcsTab:BuildOutput()
    if plan.fresh then
        local owner=Owner.read(build)
        if owner.found and not owner.native then
            Live.bind(plan,owner,true)
            Plan.save(build,plan)
        end
    end
end

-- Recent upstream saves may have one explicitly named, inactive Squire
-- ItemSet. Read it without activating the set or touching Knight slots.
function M.restore(build)
    if not enabled() or build.savers.SquirePlan then return end
    for _,node in ipairs(build.xmlSectionList or {}) do
        if node.elem=="SquirePlan" then
            if not node.attrib.gearSource and M.canKeep(build) then node.attrib.gearSource="import" end
            return
        end
    end
    local set=choice(build)
    if not set then return end
    local tab=build.itemsTab
    local plan=Plan.empty()
    plan.gearSource="import"
    local seen={}
    for i,slot in ipairs(Plan.slots) do
        local id=set[slot] and set[slot].selItemId
        local item=id and tab.items[id]
        if id and id>0 and not seen[id] and Plan.accept(item,slot,tab.items[plan.refs["Weapon 1"]]) then
            Plan.pick(plan,slot,id,item)
            seen[id]=true
        end
    end
    if not next(seen) then return end
    local flag=build.modFlag
    Plan.save(build,plan)
    build.modFlag=flag
    focus(build)
end

-- Parsing in a detached ItemsTab is essential. The native importer overwrites
-- a matching uniqueID (even nil) and can equip a newly parsed item directly.
-- Here even a collision with a Knight item cannot touch the live inventory.
local function parsePiece(tab,row)
    local result
    local scratch={items={},slots={}}
    function scratch:AddItem(item)
        item:BuildModList()
        result=item
    end
    local proxy=setmetatable({build={itemsTab=scratch,data=tab.build.data}}, {__index=tab})
    local copy=copyTable(row)
    copy.name=copy.name or ""
    copy.typeLine=copy.typeLine or copy.baseType
    copy.ilvl=tonumber(copy.ilvl) or 0
    copy.frameType=tonumber(copy.frameType)
    copy.id=nil
    proxy:ImportItem(copy,"Squire")
    return result
end

local function parseGear(tab,gear)
    local found={}
    for _,row in ipairs(gear) do
        local index=slots[(row.inventoryId or ""):match("^MercenaryCompanion(.+)$")]
        assert(index and not found[index],"Unknown or duplicate Squire slot")
        found[index]=assert(parsePiece(tab,row),"Unrecognised Squire item")
    end
    for i,item in pairs(found) do
        assert(Plan.accept(item,Plan.slots[i],found[1]),"Invalid Squire slot")
    end
    return found
end

function M.attach(tab)
    local edit=tab.controls.importCodeIn
    local filter=edit.pasteFilter
    edit.pasteFilter=function(text)
        if text:match("^%s*{") then
            -- ReplaceSel in the stock one-line box rejects the whole paste
            -- on encountering a line break. Never strip spaces in item names.
            return (text:gsub("[\r\n\t]"," "))
        end
        return filter and filter(text) or text
    end
    local native=tab.ImportItemsAndSkills
    function tab:ImportItemsAndSkills(char)
        local build=self.build
        if not enabled() then return native(self,char) end
        local supplied=char.squire and next(char.squire)
        local old=Plan.load(build)
        if not supplied and not old then return native(self,char) end
        local gear=supplied and parseGear(self,char.squire) or {}
        -- Native in-place character imports do not recreate the tab. Do
        -- not let an old local ID point to a newly equipped Knight item.
        local carry=not supplied and self.controls.keepSquire.state and M.canKeep(build)
        local selected=carry and Plan.items(old,build.itemsTab)
        local result=native(self,char)
        if Owner.native(build) then return result end
        local plan=carry and old or Plan.empty()
        plan.gearSource=carry and "kept" or "import"
        self.controls.keepSquire.state=false
        for i,slot in ipairs(Plan.slots) do
            local item=gear[i]
            if item then
                build.itemsTab:AddItem(item,true)
                Plan.pick(plan,slot,item.id,item)
            elseif carry then
                local id=old.refs[slot]
                if id<=0 or not selected[slot] or build.itemsTab.items[id]~=selected[slot] then
                    Plan.pick(plan,slot,0)
                end
            end
        end
        build.itemsTab:PopulateSlots()
        build.itemsTab:AddUndoState()
        Plan.save(build,plan)
        M.finish(build)
        return result
    end
end

function M.references(build)
    if not (enabled() and build.savers and build.itemsTab) then return end
    local plan=Plan.load(build)
    if not plan then return end
    local valid={}
    for index,slot in ipairs(Plan.slots) do
        local id=plan.refs[slot]
        local item=id>0 and build.itemsTab.items[id]
        if item and item.baseName==plan.bases[slot] and Plan.accept(item,slot,build.itemsTab.items[valid[1]]) then
            valid[index]=id
        end
    end
    if next(valid) then return valid end
end

function M.canKeep(build)
    return M.references(build)~=nil
end

local function prepared(doc)
    local nodes={}
    for _,section in ipairs(doc) do nodes[section.elem]=section end
    return nodes
end

-- The two item ID namespaces are unrelated. Move the saved item nodes
-- (including variants/roll ranges) from a detached copy, allocating fresh
-- IDs in the destination. Never fill holes in an explicitly supplied set.
function M.keep(incoming,backup,valid)
    local root=assert(common.xml.ParseXML(incoming))[1]
    local dst=prepared(root)
    if dst.SquirePlan then
        local a=dst.SquirePlan.attrib
        if a.version~="1" then return incoming end
        for i=1,#Plan.slots do
            if (tonumber(a["id"..i]) or 0)>0 then return incoming end
        end
        for i,node in ipairs(root) do
            if node==dst.SquirePlan then table.remove(root,i) break end
        end
    end
    local src=prepared(assert(common.xml.ParseXML(backup))[1])
    if not src.SquirePlan or not src.Items then return incoming end
    local ids,old={},{}
    for _,node in ipairs(dst.Items or {}) do
        if node.elem=="ItemSet" then
            for _,slot in ipairs(node) do
                local id=slot.elem=="Slot" and tonumber(slot.attrib.itemId)
                if id and id>0 then
                    if node.attrib.title=="Squire" then return incoming end
                    ids[id]=true
                end
            end
        end
        if node.elem=="Item" then ids[tonumber(node.attrib.id)]=true end
    end
    for _,node in ipairs(src.Items) do
        if node.elem=="Item" then old[tonumber(node.attrib.id)]=node end
    end
    local plan=src.SquirePlan.attrib
    local items=dst.Items or {elem="Items",attrib={}, {elem="ItemSet",attrib={id="1",title="Default"}}}
    local nextId=1
    for i=1,#Plan.slots do
        local key,base="id"..i,"base"..i
        local id=tonumber(plan[key])
        local item=id and id>0 and old[id]
        if item and plan[base] and valid[i]==id then
            while ids[nextId] do nextId=nextId+1 end
            ids[nextId]=true
            plan[key],item.attrib.id=tostring(nextId),tostring(nextId)
            table.insert(items,item)
            old[id]=nil
        else
            plan[key],plan[base]="0",nil
        end
    end
    if not dst.Items then table.insert(root,items) end
    plan.source,plan.gearSource="owner","kept"
    table.insert(root,src.SquirePlan)
    return assert(common.xml.ComposeXML(root))
end

-- dkjson also accepts comments, missing commas, and loose object keys. Check
-- the grammar first, bounding nesting before invoking the native decoder.
local function strict(text)
    local pos=1
    local function token(pattern)
        local _,last=text:find("^"..pattern,pos)
        if last then pos=last+1 return true end
    end
    local function space() token("[ \r\n\t]*") end
    local function quoted()
        assert(token('"'))
        repeat
            token('[^"%c\\]*')
            if token('"') then return end
            assert(token('\\["\\/bfnrt]') or token('\\u%x%x%x%x'))
        until false
    end
    local function value(depth)
        assert(depth<48)
        space()
        local obj=token("{")
        if obj or token("%[") then
            local close=obj and "}" or "%]"
            space()
            if token(close) then return end
            repeat
                space()
                if obj then quoted() space() assert(token(":")) end
                value(depth+1)
                space()
            until not token(",")
            assert(token(close))
        elseif text:sub(pos,pos)=='"' then quoted()
        elseif not (token("null") or token("false") or token("true")) then
            token("%-")
            assert(token("0") or token("[1-9]%d*"))
            if token("%.") then assert(token("%d+")) end
            if token("[Ee]") then assert(token("[+-]?%d+")) end
        end
    end
    value(1)
    space()
    assert(pos==#text+1)
end

local secret={token=true,accesstoken=true,refreshtoken=true,authorization=true,password=true,
    cookie=true,poesessid=true,sessionid=true,clientsecret=true,apikey=true}
local function safe(t)
    for k,v in pairs(t) do
        if type(k)=="string" and secret[k:lower():gsub("[^a-z]","")] then return false end
        if type(v)=="table" and not safe(v) then return false end
        if type(v)=="number" and math.abs(v)==math.huge then return false end
    end
    return true
end

local function array(t)
    return type(t)=="table" and getmetatable(t).__jsontype=="array"
end

local function character(text)
    assert(#text<=4*1024*1024 and utf8.isvalid(text))
    strict(text)
    local doc,endPos,err=json.decode(text)
    assert(not err and type(doc)=="table" and not text:find("%S",endPos))
    if not safe(doc) then return nil,"private" end
    local char=doc.character
    assert(type(char)=="table" and type(char.class)=="string" and type(char.level)=="number" and
        char.level==math.floor(char.level) and char.level>=1 and char.level<=100)
    local tree=main:LoadTree(latestTreeVersion)
    assert(tree.classNameMap[char.class] or tree.ascendNameMap[char.class] or tree.internalAscendNameMap[char.class])
    local p=char.passives
    assert(type(p)=="table" and array(p.hashes) and array(char.equipment))
    assert(not char.skills or array(char.skills))
    assert(not char.jewels or array(char.jewels))
    assert(char.squire==nil or (array(char.squire) and #char.squire<=6))
    p.specialisations=p.specialisations or {}
    p.jewel_data=p.jewel_data or {}
    p.skill_overrides=p.skill_overrides or {}
    char.jewels=char.jewels or {}
    char.skills=char.skills or {}
    -- Only pass data used to populate the local build. No account, URLs,
    -- last league or character name are persisted or passed to share sites.
    return {class=char.class,level=char.level,passives=p,equipment=char.equipment,
        jewels=char.jewels,skills=char.skills,squire=char.squire,name="Imported",league=""}
end

function M.decode(text)
    local ok,char,reason=pcall(character,text)
    if ok then return char,reason end
end

-- Run the native tree, jewel, item and skill loaders on a new build, never
-- on the open character. The caller owns the backup and rollback on error.
function M.render(build,character,settings)
    build:Init(false,"Imported build",'<PathOfBuilding2><Build targetVersion="0_1" level="1" characterLevelAutoMode="false"/></PathOfBuilding2>')
    assert(build.savers and not build.abortSave)
    local tab=build.importTab
    tab:ImportPassiveTreeAndJewels(character)
    build.calcsTab:BuildOutput()
    tab:ImportItemsAndSkills(character)
    local xml=assert(build:SaveDB("code"))
    build:Shutdown()
    if not settings then return xml end
    local doc=assert(common.xml.ParseXML(xml))[1]
    local src=prepared(assert(common.xml.ParseXML(settings))[1])
    for i,section in ipairs(doc) do
        local key=section.elem
        if src[key] and key~="Build" and key~="Items" and key~="Skills" and key~="Tree" and key~="SquirePlan" then
            doc[i]=src[key]
            if key=="Import" then doc[i].attrib.importLink=nil end
        end
    end
    return assert(common.xml.ComposeXML(doc))
end

return M
