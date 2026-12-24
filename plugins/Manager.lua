-- API 1 for trusted modules included in the verified application layout.
-- Tools load on demand. Background plugins start before the first build.
local Manager = { api = 1 }
Manager.__index = Manager

local function text(zh, en)
    return ZhCN and ZhCN.active and zh or en
end

local function bilingual(pair)
    return type(pair) == "table" and type(pair[1]) == "string" and type(pair[2]) == "string"
end

-- The 1.7.0 host permits new signed modules within the existing directories only.
local entrypoints = {
    ["tree-planner"] = "Adapter/CalcFixes/TreeMain",
    ["character-sync"] = "Adapter/CalcFixes/SyncMain",
    ["equipment-craft"] = "Adapter/CalcFixes/CraftMain",
    ["squire-dps"] = "Adapter/CalcFixes/SquireMain",
    ["import-help"] = "Adapter/CalcFixes/HelpMain",
}
local function valid(spec)
    return type(spec) == "table" and type(spec.id) == "string" and #spec.id <= 48
        and spec.id:match("^[a-z][a-z0-9%-]*$")
        and type(spec.module) == "string" and (spec.module:match("^Adapter/[%a%d_]+/Main$")
            or spec.module == entrypoints[spec.id])
        and type(spec.version) == "string" and spec.version:match("^%d+%.%d+%.%d+$")
        and type(spec.api) == "number" and type(spec.engines) == "table"
        and (spec.autoStart == nil or type(spec.autoStart) == "boolean")
        and type(spec.default) == "boolean" and bilingual(spec.title) and bilingual(spec.summary)
end

-- Only two literal values are accepted. A damaged preference stays off.
local function preference(path, default)
    local f = path and io.open(path, "rb")
    if not f then return default end
    local raw = f:read(4)
    f:close()
    return raw == "on"
end

local function save(path, enabled)
    local f = path and io.open(path, "wb")
    if not f then return false end
    local ok = f:write(enabled and "on" or "off")
    local closed = f:close()
    return ok and closed and preference(path, not enabled) == enabled
end

function Manager.new(app, profile)
    local self = setmetatable({
        app = app, engine = launch.versionNumber, entries = {}, byId = {},
    }, Manager)
    local ok, catalog = pcall(LoadModule, "Adapter/Catalog")
    if not ok or type(catalog) ~= "table" then
        self.invalid = true
        return self
    end
    local base = profile and profile ~= "" and profile:gsub("[/\\]+$", "") .. "/PoB2-plugin-"
    for _, spec in ipairs(catalog) do
        if valid(spec) and not self.byId[spec.id] then
            local path = base and base .. spec.id .. ".txt"
            local entry = {
                spec = spec, path = path, on = preference(path, spec.default),
                compatible = spec.api == Manager.api and spec.engines[self.engine] == true,
            }
            self.byId[spec.id] = entry
            self.entries[#self.entries+1] = entry
        else
            self.invalid = true
        end
    end
    return self
end

function Manager:enabled(id)
    local e = self.byId[id]
    return e ~= nil and e.compatible and e.on and not e.failed
end

-- Remove only this instance's dialogs, even if another popup is on top.
function Manager:_stop(e)
    local instance = e.instance
    if not instance then return end
    e.instance = nil
    local popups = self.app.popups
    for i = #popups, 1, -1 do
        if popups[i].pluginOwner == instance then table.remove(popups, i) end
    end
    if instance.shutdown then
        local ok, err = pcall(instance.shutdown, instance)
        if not ok then e.lastError = err end
    end
end

function Manager:shutdown()
    for _, e in ipairs(self.entries) do self:_stop(e) end
end

function Manager:setEnabled(id, enabled)
    local e = self.byId[id]
    if not e or not e.compatible or type(enabled) ~= "boolean" then return false end
    if enabled == e.on then return true end
    if not save(e.path, enabled) then return false end
    e.on, e.failed = enabled, nil
    if not enabled then self:_stop(e)
    elseif e.spec.autoStart then
            self:_start(e)
            if e.spec.id=="tree-planner" and e.failed then self.invalid=true end
        end
    return true
end

function Manager:_fail(e, err)
    e.failed, e.lastError = true, err
    self:_stop(e)
    -- Keep raw errors local. They may contain paths or imported build data.
    local messages = self.app.toastMessages
    if messages then
        messages[#messages+1] = text(e.spec.title[1].." 已暂停", e.spec.title[2].." stopped")
            .. "\n" .. text("可在插件管理中重试。", "Retry in Plugins.")
    end
    return false
end

function Manager:_start(e)
    if not e or not self:enabled(e.spec.id) then return false end
    if not e.instance then
        local ok, instance = pcall(LoadModule, e.spec.module)
        if not ok then return self:_fail(e, instance) end
        if type(instance) ~= "table" or type(instance.open) ~= "function" then
            return self:_fail(e, "Expected a plugin with an open method")
        end
        e.instance = instance
        if instance.init then
            local started, err = pcall(instance.init, instance, self.app, self)
            if not started then return self:_fail(e, err) end
        end
    end
    return e.instance ~= nil
end

function Manager:start()
    for _, e in ipairs(self.entries) do
        if e.spec.autoStart then
            self:_start(e)
            if e.spec.id=="tree-planner" and e.failed then self.invalid=true end
        end
    end
end

function Manager:open(id, ...)
    local e = self.byId[id]
    if self.app.popups[1] or not self:_start(e) then return false end
    local ok, err = pcall(e.instance.open, e.instance, ...)
    if not ok then return self:_fail(e, err) end
    return self:enabled(id)
end

function Manager:retry(id)
    local e = self.byId[id]
    if not e or not e.failed or self.app.popups[1] then return false end
    e.failed, e.lastError = nil, nil
    return self:open(id)
end

function Manager:tick()
    for _, e in ipairs(self.entries) do
        local instance = e.instance
        if instance and instance.tick then
            local ok, err = pcall(instance.tick, instance)
            if not ok then self:_fail(e, err) end
        end
    end
end

-- A callback may outlive an instance (e.g. after a retry). Do not let it
-- change the next instance or mark that instance as faulty.
function Manager:guard(id, fn)
    local e = self.byId[id]
    local owner = e and e.instance
    local function finish(ok, ...)
        if ok then return ... end
        if e.instance == owner then self:_fail(e, (...)) end
    end
    return function(...)
        if owner and e.instance == owner then return finish(pcall(fn, ...)) end
    end
end

function Manager:popup(id, ...)
    local e = self.byId[id]
    if not e or not e.instance then return end
    local popup = self.app:OpenPopup(...)
    popup.pluginOwner = e.instance
    popup.Draw = self:guard(id, popup.Draw)
    popup.ProcessInput = self:guard(id, popup.ProcessInput)
    return popup
end

local function status(e)
    if not e.compatible then return "^xFFAE70"..text("版本不兼容", "Incompatible") end
    if not e.on then return "^8"..text("已停用", "Disabled") end
    if e.failed then return "^xFFAE70"..text("异常暂停", "Stopped") end
    return "^x84D6A5"..text("已启用", "Enabled")
end

function Manager:show(page)
    local app = self.app
    if app.popups[1] then return end
    local perPage, count = 6, #self.entries
    local pages = math.max(1, math.ceil(count / perPage))
    page = math.max(1, math.min(pages, page or 1))
    local offset = (page - 1) * perPage
    local c, diskError = {}, false
    local left = {"TOPLEFT", nil, "TOPLEFT"}
    local function label(x, y, h, value, anchor)
        return new("LabelControl"):LabelControl(anchor or left, {x,y,0,h}, value)
    end
    local function button(x, y, w, value, action)
        return new("ButtonControl"):ButtonControl(left, {x,y,w,24}, value, action)
    end
    c.header = label(22, 27, 16, function()
        return "^8"..text("原版 ", "Engine ")..self.engine.."    ·    API "..self.api
    end)
    c.count = label(-22, 27, 16, function()
        local n = 0
        for _, e in ipairs(self.entries) do
            if self:enabled(e.spec.id) then n = n + 1 end
        end
        return "^8"..text("已启用 ", "Enabled ")..n.." / "..count
    end, {"TOPRIGHT", nil, "TOPRIGHT"})
    local function close() app:ClosePopup() end
    if count == 0 then
        c.empty = label(22, 68, 16, function() return text("暂无可用插件", "No plugins available") end)
    end
    for row = 1, math.min(perPage, count - offset) do
        local e = self.entries[offset+row]
        local spec, y = e.spec, 60 + (row-1)*66
        c["title"..row] = label(22,y,19,function()
            return "^xD7C599"..text(unpack(spec.title)).."  ^8v"..spec.version
        end)
        c["status"..row] = label(-229,y+2,16,function() return status(e) end,
            {"TOPRIGHT", nil, "TOPRIGHT"})
        c["summary"..row] = label(22,y+29,16,function()
            local summary=e.instance and e.instance.summary
            return "^7"..text(unpack(bilingual(summary) and summary or spec.summary))
        end)
        local toggle = button(394, y-2, 90, function()
            if e.on then return text("停用", "Disable") end
            return text("启用", "Enable")
        end, function()
            diskError = not self:setEnabled(spec.id, not e.on)
        end)
        toggle.enabled = e.compatible
        c["toggle"..row] = toggle
        local open = button(494, y-2, 92, function()
            if e.failed then return text("重试", "Retry") end
            return text("打开", "Open")
        end, function()
            close()
            if e.failed then self:retry(spec.id) else self:open(spec.id) end
        end)
        open.enabled = function() return e.compatible and e.on end
        c["open"..row] = open
    end
    local bottom = 60 + math.max(1, math.min(perPage, count)) * 66
    if pages > 1 then
        c.prev = button(22, bottom, 86, function() return text("上一页", "Prev") end,
            function() close() self:show(page-1) end)
        c.prev.enabled = page > 1
        c.page = label(121, bottom+4, 16, page.." / "..pages)
        c.next = button(188, bottom, 86, function() return text("下一页", "Next") end,
            function() close() self:show(page+1) end)
        c.next.enabled = page < pages
        bottom = bottom + 40
    end
    c.note = label(22, bottom+4, 15, function()
        if diskError then return "^xFFAE70"..text("无法保存开关，请检查档案目录权限。", "Cannot save settings. Check profile permissions.") end
        if self.invalid then return "^xFFAE70"..text("已跳过无效的插件信息。", "Invalid catalog entries were skipped.") end
        return "^8"..text("开关保存在当前档案中。", "Settings are per profile.")
    end)
    c.addonUpdates = button(366, bottom, 114, function() return text("插件更新", "Updates") end, function()
        close()
        launch:CheckForUpdate(false)
    end)
    c.close = button(494, bottom, 92, function() return text("关闭", "Close") end, close)
    return app:OpenPopup(608, bottom+44, function() return text("插件管理", "Plugins") end, c, nil, nil, "close")
end

return Manager
