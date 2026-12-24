-- Passive planning for tree 1_0. Loaded as a separate F8 plugin, from the
-- existing 1.7.0 signed feature namespace. The core and profile stay native.
local wt=LoadModule("Adapter/CalcFixes/WeaponTrees")
local T={ id="tree-planner", showHidden=true }
local function L(zh,en) return ZhCN.active and zh or en end
local function name(n) return ZhCN.active and ZhCN.translate(n.dn) or n.dn end
local function group(m)
    return m==0 and L("公共","Shared") or L("武器组 ","Set ")..string.rep("I",m)
end
local function permitted(spec,n,m)
    return n and n.alloc and spec:CanPathThroughAllocMode(m,n)
end

-- Manifold Master grants one free Weapon Mastery per set. They are
-- ascendancy nodes, but their owner is the set and they cost no spec points.
function T.mastery(spec,n)
    return spec.treeVersion=="1_0" and n and n.isOnlyWeaponSet and n.isFreeAllocate and n.ascendancyName=="Master at Arms"
        and n.stringId and n.stringId:match("^AscendancyDuelist1Style%dChoice%dNotable")
        and spec.nodes[50042] and isValueInArray(spec.nodes[50042].linked,n)~=nil
end

function T.lock(spec,node,mode)
    if not node or spec.treeVersion~="1_0" then return end
    mode=mode or (node.alloc and node.allocMode) or spec.allocMode or 0
    local r=node.variantRequirement
    if r then
        local parent=spec.nodes[r.nodeId]
        if not r.effectId or not spec:IsNodeVariantVisible(node) or not permitted(spec,parent,mode) then
            return L("请先在「"..(parent and name(parent) or "战团").."」选择对应分支。","Choose the corresponding Warband first.")
        end
    end
    local c=node.unlockConstraint
    if not c then return end
    local missing
    for _,id in ipairs(c.nodes) do
        local n=spec.nodes[id]
        if not permitted(spec,n,mode) then
            missing=missing or {}
            local suffix=n and n.alloc and (" ("..group(n.allocMode)..")") or ""
            missing[#missing+1]=(n and name(n) or tostring(id))..suffix
        end
    end
    if missing then
        local header=c.ascendancy and (ZhCN.active and ZhCN.translate(c.ascendancy) or c.ascendancy) or group(mode)
        return header..L(" 还需分配："," requires: ")..table.concat(missing,L("、",", "))
    end
end

function T.validate(spec)
    -- An incomplete imported gate must not become a free bridge or a source
    -- of stats. Remove invalid gates before finding reachable allocations.
    local removed=false
    local changed=true
    while changed do
        changed=false
        for _,n in pairs(spec.allocNodes) do
            -- A quest reward belongs to the character. Native allocation
            -- may copy the toolbar weapon set onto these detached nodes.
            if n.isQuestReward then n.allocMode=0 end
            if n.unlockConstraint and T.lock(spec,n,n.allocMode or 0)
                    or T.mastery(spec,n) and not spec.allocNodes[50042] then
                spec:DeallocSingleNode(n)
                changed,removed=true,true
            end
        end
    end
    return removed
end

function T.dependencies(spec)
    for _,n in pairs(spec.allocNodes) do
        if n.unlockConstraint then
            for _,req in ipairs(n.unlockConstraint.nodes) do
                local root=spec.allocNodes[req]
                if root then
                    -- Removing a prerequisite also refunds the hub and any
                    -- spokes whose only route to the start passes through it.
                    for _,dependent in ipairs(n.depends) do
                        if not isValueInArray(root.depends,dependent) then
                            table.insert(root.depends,dependent)
                        end
                    end
                end
            end
        end
    end
end

function T.reportable(b,n)
    local env=b.calcsTab and b.calcsTab.mainEnv
    local active=env and env.weaponSet or 1
    if b.spec.treeVersion~="1_0" then return true end
    if n.alloc and (n.allocMode or 0)>0 and n.allocMode~=active then return false end
    if n.type=="OnlyImage" or T.lock(b.spec,n,active) then return false end
    return true
end

local function invalidate(b)
    b.buildFlag=true
    b.treeTab.viewer.searchStrCached=nil
end
function T:init(app,manager)
    self.app,self.manager,self.enabled=app,manager,true
    modLib.zhTree=self
    wt.install()
    local b=app.mode=="BUILD" and app.modes.BUILD
    if b and b.spec and b.treeTab then invalidate(b) end
end
function T:shutdown()
    self.enabled=false
    modLib.zhTree=nil
    wt.uninstall()
    local b=self.app.mode=="BUILD" and self.app.modes.BUILD
    if b and b.spec and b.treeTab then invalidate(b) end
end

function T:choose(b,mode)
    if mode<0 or mode>b.itemsTab:GetWeaponSetCount() then return end
    b.spec.allocMode=mode
    self.lastSpec,self.lastMode=b.spec,mode
    if mode>0 and b.itemsTab.activeItemSet.weaponSet~=mode then
        b.itemsTab.controls["weaponSwap"..mode]:Click()
    end
    invalidate(b)
end
function T:tick()
    local b=self.app.mode=="BUILD" and self.app.modes.BUILD
    if not b or not b.spec or b.viewMode~="TREE" or b.spec.treeVersion~="1_0" then return end
    local spec=b.spec
    if spec~=self.lastSpec then
        self.lastSpec,self.lastMode=spec,spec.allocMode
    elseif self.lastMode~=spec.allocMode then
        self:choose(b,spec.allocMode)
    end
end

local hubId=48549
-- Only offer a deliberate, undoable reconstruction on the exact known cluster.
-- Never guess a character's passives during import.
function T.plan(spec)
    local hub=spec.nodes[hubId]
    if spec.treeVersion~="1_0" or not hub or hub.alloc or not hub.unlockConstraint then return end
    local allowed={[53835]=true,[24344]=true,[29530]=true}
    local ids=hub.unlockConstraint.nodes
    if #ids~=3 then return end
    local root, owner, extra=false,0,{hub}
    for _,id in ipairs(ids) do
        local n=spec.nodes[id]
        if not n or not allowed[id] or not isValueInArray(hub.linked,n) then return end
        if n.alloc then
            root=root or n.connectedToStart
            if (n.allocMode or 0)>0 then
                if owner>0 and owner~=n.allocMode then return end
                owner=n.allocMode
            end
        else
            extra[#extra+1]=n
        end
    end
    if root then return extra,owner>0 and owner or (spec.allocMode or 0) end
end

function T:complete(b)
    local spec=b.spec
    local extra,m=T.plan(spec)
    if not extra or m>b.itemsTab:GetWeaponSetCount() then return false end
    local before=spec:CreateUndoState()
    for _,n in ipairs(extra) do
        n.alloc,n.allocMode=true,m
        spec.allocNodes[n.id]=n
    end
    spec:BuildAllDependsAndPaths()
    for _,n in ipairs(extra) do
        if not n.alloc or not n.connectedToStart then
            spec:RestoreUndoState(before)
            return false
        end
    end
    spec:AddUndoState()
    b.modFlag=true
    self:choose(b,m)
    return true
end
local function display(v)
    if type(v)~="number" or v~=v or v==math.huge then return "—" end
    return (formatNumSep(string.format("%.0f",v)))
end

-- Use the full native environment per set. In 0.26.0 some support and
-- skill predicates read activeItemSet directly even with an override.
local function damage(out)
    if out.SquireActive then return out.SquireDPS end
    return out.CombinedDPS
end
local function calculate(b,m,groupIndex)
    local calcs=b.calcsTab.calcs
    local env=calcs.initEnv(b,"CALCULATOR",{weaponSet=m,mainSocketGroup=groupIndex})
    calcs.perform(env)
    local skill=env.player.mainSkill
    local flags=skill and skill.activeEffect and skill.activeEffect.statSet and skill.activeEffect.statSet.skillFlags
    local g=b.skillsTab.socketGroupList[groupIndex]
    local result=env.player.output
    local reason
    if g and g["set"..m]==false then
        reason=L("主技能未勾选此组","Skill not assigned")
    elseif not g or not skill or skill.socketGroup~=g or not flags or (flags.disable and not result.SquireActive) then
        reason=L("主技能不可用","Skill unavailable")
    end
    if not reason and result.SquireActive and not result.SquireDPS then reason=L("请先配置 F6","Check F6") end
    return { dps=not reason and damage(result) or nil, ehp=result.TotalEHP, reason=reason }
end
function T.compare(b)
    local rows={}
    local items=b.itemsTab.activeItemSet
    local previous=items.weaponSet
    local index=b.mainSocketGroup
    local using={}
    for i,g in ipairs(b.skillsTab.socketGroupList) do using[i]={g,g.usingSkillSet} end
    for m=1,b.itemsTab:GetWeaponSetCount() do
        items.weaponSet=m
        local ok,row=pcall(calculate,b,m,index)
        items.weaponSet=previous
        rows[m]=ok and row or {reason=L("无法计算","Could not calculate")}
    end
    for _,entry in ipairs(using) do entry[1].usingSkillSet=entry[2] end
    -- Rebuild derived caches in the original context on the next frame.
    b.buildFlag=true
    return rows
end

function T:focus(b)
    local tab=b.treeTab
    local n=b.spec.nodes[hubId]
    if not n then return end
    self.showHidden=true
    b.viewMode="TREE"
    tab.jumpToNode=n
    tab.viewer.searchStrCached=nil
end

local function toggle(b)
    T.showHidden=not T.showHidden
    b.treeTab.viewer.searchStrCached=nil
    b.treeTab.viewer.hoverNode=nil
end
function T:toolbar(tab,v)
    local b,spec,c=tab.build,tab.build.spec,tab.controls
    if not c.zhTreeMode0 or tab.zhPlanner~=self then
        tab.zhPlanner=self
        local function button(key,label,action,hint)
            local btn=new("ButtonControl"):ButtonControl(nil,{0,0,0,22},label,self.manager:guard(self.id,action))
            btn.tooltipText=hint
            btn.shown=function() return self.enabled and b.spec.treeVersion=="1_0" end
            c[key]=btn
            return btn
        end
        for m=0,3 do
            local btn=button("zhTreeMode"..m,function()
                return (m==0 and "^7" or colorCodes["WEAPONSET"..m])..group(m)
            end,function() self:choose(b,m) end,function()
                return m==0 and L("公共点对所有武器组生效。","Shared passives affect all sets.")
                    or L("切换装备并为此组加点。其他组的天赋会保留。","Switch weapons and edit this set only.")
            end)
            btn.locked=function() return b.spec.allocMode==m end
            btn.shown=function()
                return self.enabled and b.spec.treeVersion=="1_0" and m<=b.itemsTab:GetWeaponSetCount()
            end
        end
        button("zhTreeCompare",function() return L("对比 DPS","Compare") end,
            function() self.manager:open(self.id) end,
            L("比较各组主技能 DPS 和有效生命池，也可补齐双姝之相。","Compare damage, defence and inspect the hidden hub."))
        button("zhTreeHidden",function() return self.showHidden and L("隐藏点 · 显示","Locked · On") or L("隐藏点 · 关闭","Locked · Off") end,
            function() toggle(b) end,L("显示带锁的天赋，悬停查看效果与条件。","Reveal locked passives and inspect their requirements."))
        button("zhTreeSisters",function() return L("双姝之相","Sisters") end,
            function() self:focus(b) end,L("定位冰霜、火焰和闪电天赋之间的隐藏点。","Focus the hidden elemental cluster."))
        c.zhTreeSummary=new("LabelControl"):LabelControl(nil,{0,0,0,15},function()
            local env=b.calcsTab.mainEnv
            local out=b.calcsTab.mainOutput
            if not env or not out then return "" end
            local active=env.weaponSet or 1
            local mismatch=b.spec.allocMode>0 and active~=b.spec.allocMode
            return (mismatch and "^xF4C57C" or "^8")..(mismatch and L("此组不可用，主技能按 ","Skill unavailable, using ") or L("主技能按 ","Skill uses "))..string.rep("I",active)
                ..L(" 组计算   ","   ")..(out.SquireActive and L("^7侍从 DPS ","^7Squire DPS ") or "^7DPS ")..display(damage(out)).."    ^8EHP ^7"..display(out.TotalEHP)
        end)
    end
    local x,y=v.x+6,v.y+4
    local function place(key,w)
        if x+w>v.x+v.width-4 and x>v.x+6 then x,y=v.x+6,y+26 end
        c[key].x,c[key].y,c[key].width=x,y,w
        x=x+w+4
    end
    place("zhTreeMode0",64)
    for m=1,b.itemsTab:GetWeaponSetCount() do place("zhTreeMode"..m,82) end
    place("zhTreeCompare",94)
    place("zhTreeHidden",112)
    place("zhTreeSisters",90)
    local info=c.zhTreeSummary
    info.x,info.y=x+8,y+4
    local limit=v.x+v.width-4
    info.shown=function() return self.enabled and b.spec.treeVersion=="1_0" and info.x+info.width()<limit end
    return y-v.y+26
end

function T:open()
    local b=self.app.mode=="BUILD" and self.app.modes.BUILD
    local c,anchor={},{"TOPLEFT",nil,"TOPLEFT"}
    local function label(key,x,y,text,size)
        c[key]=new("LabelControl"):LabelControl(anchor,{x,y,0,size or 16},text)
    end
    local function button(key,x,y,w,text,fn)
        c[key]=new("ButtonControl"):ButtonControl(anchor,{x,y,w,24},text,fn)
    end
    local function close() self.app:ClosePopup() end
    local function popup(height)
        button("close",530,height-41,84,L("关闭","Close"),close)
        self.manager:popup(self.id,636,height,L("天赋规划","Passive planner"),c,nil,nil,"close")
    end
    if not b or not b.spec or b.spec.treeVersion~="1_0" then
        label("message",22,38,L("请打开 1.0 天赋树的构筑。","Open a build with a 1.0 passive tree."))
        popup(112)
        return
    end
    local spec=b.spec
    local rows=self.compare(b)
    local _,_,_,_,one,two,three=spec:CountAllocNodes()
    local points={one,two,three}
    local max=(b.maxWeaponSets or 0)+(b.calcsTab.mainOutput.PassivePointsToWeaponSetPoints or 0)
    label("title",22,30,L("^xE8CC9E武器组和天赋对比","^xE8CC9EWeapon sets and passives"),18)
    label("explain",22,56,L("^8同一主技能，分别使用每组的装备和天赋。切换后可在树上加点。","^8Same main skill, each set's own equipment and passives."))
    label("a",22,90,L("^8武器组","^8Set"))
    label("b",133,90,L("^8专属点数","^8Points"))
    label("d",248,90,b.calcsTab.mainOutput.SquireActive and L("^8侍从 DPS","^8Squire DPS") or L("^8主技能 DPS","^8Skill DPS"))
    label("e",436,90,L("^8有效生命池","^8EHP"))
    for m,row in ipairs(rows) do
        local y=120+(m-1)*35
        label("set"..m,22,y,colorCodes["WEAPONSET"..m]..group(m))
        label("pts"..m,139,y,(points[m]>max and "^xF4C57C" or "^7")..points[m].." / "..max)
        label("dps"..m,248,y,row.reason and ("^xF4C57C"..row.reason) or "^x8EE7BF"..display(row.dps))
        label("ehp"..m,436,y,"^xBDDAFF"..display(row.ehp))
        button("select"..m,530,y-5,84,L("编辑","Edit"),function()
            close()
            b.viewMode="TREE"
            self:choose(b,m)
        end)
    end
    local y=124+#rows*35
    local extra,m=T.plan(spec)
    local node=spec.nodes[hubId]
    label("hub",22,y,L("^xE8CC9E双姝之相","^xE8CC9EAspect of the Sisters"),18)
    button("focus",530,y-4,84,L("定位","Locate"),function() close() self:focus(b) end)
    if extra then
        label("status",22,y+32,L("游戏中已点亮全部四点时，可沿已连接的分支补回旧版导入时丢失的点。","For older imports where all four were allocated in game."),15)
        local names={}
        for _,n in ipairs(extra) do names[#names+1]=name(n) end
        label("adds",22,y+56,"^8"..group(m).."   +"..#extra.."    "..table.concat(names,L("、",", ")),14)
        button("restore",22,y+89,154,L("补齐四点","Restore cluster"),function()
            if self:complete(b) then close() self:focus(b)
            else c.status.label=L("^1未接通，已取消操作。","^1No valid connection. Change cancelled.") end
        end)
        label("undo",188,y+94,L("^8Ctrl+Z 撤销，保存前请核对点数。","^8Undo with Ctrl+Z. Check points before saving."),14)
    else
        local allocated=node and node.alloc
        label("status",22,y+33,allocated and ("^x8EE7BF"..L("已分配，属于","Allocated in ")..group(node.allocMode))
            or L("请在公共树或同一组点亮三个前置，再分配中心天赋。","Allocate all three requirements in the same set or on the shared tree."))
        label("hint",22,y+61,L("^8悬停查看效果与条件。未解锁的天赋不计入当前数值。","^8Hover for details. Locked passives do not grant stats."),15)
    end
    popup(y+131)
end
return T
