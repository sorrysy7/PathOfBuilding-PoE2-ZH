-- Separate, revision-scoped jobs for a whole-loadout scan and on-demand
-- crafting advice. Never hold a running calculator across build changes.
local Engine = LoadModule("Adapter/GearAdvisor/Engine")
local Preview = LoadModule("Adapter/GearAdvisor/Preview")
local Rankings = LoadModule("Adapter/GearAdvisor/Rankings")
local Affixes = LoadModule("Adapter/GearAdvisor/Affixes")
local Report = {}
Report.__index = Report

function Report.new(build)
    return setmetatable({ build=build },Report)
end

function Report:changed()
    return self.revision~=self.build.outputRevision or self.tab~=self.build.itemsTab
        or self.language~=ZhCN.active or self.config~=self.build.configTab.activeConfigSetId
end

function Report:questSpirit()
    local value,total=0,0
    local spec=self.build.spec
    for id,node in pairs(spec.nodes) do
        if node.isQuestReward then
            for _,mod in ipairs(node.modList) do
                if mod.name=="Spirit" and mod.type=="BASE" and type(mod.value)=="number" then
                    total=total+mod.value
                    if spec.allocNodes[id] then value=value+mod.value end
                end
            end
        end
    end
    return value,total
end

function Report:start(kind,job)
    self.kind,self.error,self.done,self.total=kind,nil,0,0
    self.task=coroutine.create(function()
        job(function(done,total,partial)
            self.done,self.total=done,total
            if partial then self.partial[#partial]=partial[#partial] end
            -- Headless tests may have a constant clock. Also cap work by count.
            self.batch=self.batch+1
            if self.batch>=8 or GetTime()-self.startTime>=12 then coroutine.yield() end
        end)
    end)
end

function Report:scan()
    local b=self.build
    self.revision,self.tab,self.language,self.config=b.outputRevision,b.itemsTab,ZhCN.active,b.configTab.activeConfigSetId
    self.slots,self.partial,self.drafts,self.filling=nil,{},{},nil
    self.scratch=nil
    self.entries=Engine.activeSlots(b)
    self.spirit,self.maxSpirit=self:questSpirit()
    self.squire=b.calcsTab.mainOutput.SquireActive
    self.skillHint=Engine.skillHint(b)
    self:start("scan",function(progress)
        while main.uniqueDB.loading or main.rareDB.loading or b.buildFlag do coroutine.yield() end
        local scratch=Preview.build(b,{})
        local slots=Rankings.scan(scratch,progress)
        -- The stock database has no templates for some bases. Compare a
        -- rolled rare on the same base only where the normal pool is empty.
        for _,slot in ipairs(self.partial) do
            if not slot.score and slot.entry.current then
                self.filling=slot.entry.label
                local key=slot.entry.name.."/balanced/current"
                local result,why=Affixes.suggest(scratch,slot.entry,"balanced",progress)
                self.drafts[key]={result=result,why=why}
                if result then
                    local candidate={key="target:"..key,item=result.item,label=result.baseName}
                    local row=Engine.evaluate(scratch,candidate,slot.entry.name)[1]
                    if row then Rankings.supplement(slots,slot,row) end
                end
            end
        end
        self.scratch=scratch
        self.slots,self.partial,self.filling=slots,nil,nil
    end)
end

function Report:craft(slot,mode,level)
    local key=slot.entry.name.."/"..mode.."/"..tostring(level or "current")
    self.key=key
    self.task,self.error=nil,nil
    if self.drafts[key] then return end
    self:start("craft",function(progress)
        local scratch=Preview.build(self.build,{})
        local result,why=Affixes.suggest(scratch,slot.entry,mode,progress,level)
        self.drafts[key]={result=result,why=why}
    end)
end

function Report:legendary(slot,mode)
    return Rankings.sorted(slot,mode)
end

function Report:tick()
    if not self.task then return end
    self.startTime,self.batch=GetTime(),0
    local ok,err=coroutine.resume(self.task)
    if not ok then self.error=err or "Unknown error" end
    if not ok or coroutine.status(self.task)=="dead" then
        self.task=nil
        return true
    end
end

return Report
