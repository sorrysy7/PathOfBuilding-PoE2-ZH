-- Disposable planning state. No saved builds, profile files or online services.
local Engine = LoadModule("Adapter/GearAdvisor/Engine")
local Preview = LoadModule("Adapter/GearAdvisor/Preview")
local Session = {}
Session.__index = Session

function Session.new(build)
    local self = setmetatable({
        itemsTab = build.itemsTab, build = build, pasted = {}, prices = {}, steps = {},
        mode = "damage", nextID = 0, rows = {}, results = {}, spent = 0,
    }, Session)
    self.examples = #Engine.candidates(build) == 0
    self.autoExamples = self.examples
    return self
end

function Session:paste(raw)
    if type(raw) ~= "string" or #raw > 32768 or raw:find("%z") or not raw:find("[\r\n]") then
        return "invalid"
    end
    if #self.pasted >= 100 then return "limit" end
    local ok, item = pcall(function() return new("Item"):Item(raw) end)
    if not ok or not item or not item.base or not item.type or item.base.flask or item.base.charm
        or item.type == "Jewel" or item.type == "Abyss Jewel" then return "invalid" end
    for _, candidate in ipairs(self.pasted) do
        if candidate.item.raw == item.raw then return "duplicate" end
    end
    self.nextID = self.nextID + 1
    table.insert(self.pasted, {item=item, label=item.name, key="paste:"..self.nextID})
    if self.autoExamples then self.examples, self.autoExamples = false, false end
    self.bySlot = false
    self:refresh()
    return "pasted"
end

function Session:rank()
    local remaining = self.budget and math.max(0, self.budget - self.spent)
    local ranked = Engine.rank(self.rows, self.mode, remaining, self.prices)
    self.results = {}
    local seen = {}
    for _, row in ipairs(ranked) do
        if not self.bySlot or not seen[row.slot] then
            table.insert(self.results, row)
            seen[row.slot] = true
        end
    end
    self.valid = 0
    for _, row in ipairs(self.results) do
        if not row.reason then self.valid = self.valid + 1 end
    end
    self.page = 1
end

-- Recreate the comparison baseline for each step. Never add percentages across
-- slots. The second ring must be evaluated against the first ring's new stats.
function Session:refresh()
    self.revision, self.language = self.build.outputRevision, ZhCN.active
    self.rows, self.results, self.queue = {}, {}, {}
    self.message, self.cursor, self.page, self.failed, self.valid = nil, 1, 1, 0, 0
    self.scratch, self.spirit, self.filtered = nil, nil, 0
    self.busy = true
    self.used, self.locked, self.spent, self.unknown = {}, {}, 0, false
    for _, step in ipairs(self.steps) do
        self.used[step.key], self.locked[step.slot] = true, true
        self.spent = self.spent + (step.price or 0)
        if not step.price then self.unknown = true end
    end
    local function add(candidate)
        if not self.used[candidate.key] then table.insert(self.queue, candidate) end
    end
    for _, candidate in ipairs(self.pasted) do add(candidate) end
    for _, candidate in ipairs(Engine.candidates(self.build)) do add(candidate) end
    self.waiting = self.examples and main.rareDB.loading
    if self.examples and not self.waiting then
        for name, template in pairsSortByKey(main.rareDB.list) do
            add({item=template, label=name, key="rare:"..name})
        end
    end
end

function Session:step(row)
    if self.busy or not row or row.reason or self.used[row.key] or self.locked[row.slot] then return end
    table.insert(self.steps, row)
    self:refresh()
end

function Session:tick()
    if self.build.outputRevision ~= self.revision then
        self.steps, self.prices = {}, {}
        self:refresh()
        self.message = "changed"
    elseif self.language ~= ZhCN.active or (self.waiting and not main.rareDB.loading) then
        self:refresh()
    end
    if not self.busy or self.waiting then return end
    if not self.scratch then
        local ok, value = pcall(Preview.build, self.build, self.steps)
        if not ok or not value then
            if #self.steps > 0 then
                table.remove(self.steps)
                self:refresh()
                self.message = "stepError"
            else
                self.busy, self.message = false, "previewError"
            end
            return
        end
        self.scratch = value
        self.spirit = value.calcsTab.mainOutput.SpiritUnreserved
    end
    local start = GetTime()
    while self.cursor <= #self.queue do
        local candidate = self.queue[self.cursor]
        local ok, rows = pcall(Engine.evaluate, self.scratch, candidate)
        if ok and rows then
            for _, row in ipairs(rows) do
                if not self.locked[row.slot] then
                    if row.skillConflict then self.filtered=self.filtered+1
                    else table.insert(self.rows,row) end
                end
            end
        else
            self.failed = self.failed + 1
        end
        self.cursor = self.cursor + 1
        if GetTime() - start >= 12 then return end
    end
    -- Hover comparisons continue to use this step until refresh or close.
    self.busy = false
    self:rank()
end

return Session
