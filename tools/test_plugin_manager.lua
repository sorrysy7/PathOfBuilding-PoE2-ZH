-- From the repository root: luajit tools/test_plugin_manager.lua
-- Uses in-memory profiles. No installed plugins, builds or preferences are touched.
local Manager = dofile("plugins/Manager.lua")
local bundled = dofile("plugins/Catalog.lua")
local gear = bundled[1]
local catalog = {gear}
assert(gear.id == "gear-advisor" and gear.module == "Adapter/GearAdvisor/Main")
local function plugin(id, module)
    local spec = {}
    for k, v in pairs(gear) do spec[k] = v end
    spec.id, spec.module = id, "Adapter/"..module.."/Main"
    catalog[#catalog+1] = spec
    return spec
end
plugin("other", "Other")
plugin("old", "Old").api = 99
plugin("future", "Future").engines = { ["9.9.9"] = true }
plugin("missing", "Missing")
plugin("broken", "Broken")
plugin("overflow", "Overflow") -- exercise page two with six rows per page
plugin("other", "Duplicate")
plugin("../bad", "Bad")

local files, writable = {}, true
function io.open(path, mode)
    assert(path:match("^profile%d/PoB2%-plugin%-[a-z%-]+%.txt$"))
    if mode == "wb" and not writable or mode == "rb" and not files[path] then return nil end
    return {
        write = function(_, value) files[path] = value return true end,
        read = function(_, limit) return files[path]:sub(1, limit) end,
        close = function() return true end,
    }
end
launch, ZhCN = { versionNumber = "0.28.0" }, { active = true }
local app = { popups = {}, toastMessages = {} }
function app:OpenPopup(_, _, title, controls)
    local popup = { controls = controls, title = title,
        Draw = function() error("simulated renderer error") end,
        ProcessInput = function() return true end,
    }
    table.insert(self.popups, 1, popup)
    return popup
end
function app:ClosePopup() table.remove(self.popups, 1) end
function new(class)
    return { [class] = function(_, _, _, label, action)
        return { label = label, click = action }
    end }
end

local loads, stopped, ticks, otherTicks = 0, 0, 0, 0
local failTick = false
function LoadModule(name)
    if name == "Adapter/Catalog" then return catalog end
    loads = loads + 1
    if name == gear.module then
        return {
            init = function(self, host, manager)
                assert(host == app)
                self.manager = manager
            end,
            open = function(self) self.manager:popup(gear.id, 300, 100, "Test", {}) end,
            tick = function()
                if failTick then error("simulated error") end
                ticks = ticks+1
            end,
            shutdown = function() stopped = stopped+1 end,
        }
    elseif name == "Adapter/Other/Main" then
        return { open = function() end, tick = function() otherTicks = otherTicks+1 end }
    elseif name == "Adapter/Broken/Main" then
        return { init = function() error("init") end, open = function() error("open") end,
                 shutdown = function() error("shutdown") end }
    end
    error("missing module")
end

local m = Manager.new(app, "profile1/")
assert(m.invalid and #m.entries == 7 and m:enabled(gear.id))
assert(not m:open("invalid") and not m:open("old") and not m:open("future") and loads == 0)
local menu = m:show()
assert(menu.title() == "插件管理")
ZhCN.active = false
assert(menu.title() == "Plugins")
menu.controls.next.click()
assert(app.popups[1].controls.prev.enabled and app.popups[1].controls.open1)
assert(not app.popups[1].controls.open2)
app.popups[1].controls.prev.click()
local row = app.popups[1].controls
row.toggle1.click()
assert(not m:enabled(gear.id) and not row.open1.enabled())
assert(not Manager.new(app, "profile1"):enabled(gear.id))
assert(Manager.new(app, "profile2"):enabled(gear.id))
writable = false
row.toggle1.click()
assert(not m:enabled(gear.id) and row.note.label():find("Cannot save"))
writable = true
row.toggle1.click()
assert(Manager.new(app, "profile1"):enabled(gear.id) and loads == 0)
row.close.click()
assert(not m:open("missing") and not m:open("broken"))
assert(m:open("other") and m:open(gear.id))
local cb = m:guard(gear.id, function(x) return x, nil, x*2 end)
local a, b, c = cb(3)
assert(a == 3 and b == nil and c == 6 and app.popups[1]:ProcessInput())
m:tick()
assert(ticks == 1 and otherTicks == 1)
local unrelated = app:OpenPopup(200, 100, "Unrelated", {})
failTick = true
m:tick()
assert(not m:enabled(gear.id) and stopped == 1 and otherTicks == 2)
assert(#app.popups == 1 and app.popups[1] == unrelated)
app:ClosePopup()
failTick = false
local retry = m:show().controls.open1
assert(retry.label() == "Retry")
retry.click()
assert(m:enabled(gear.id) and not cb(10))
app.popups[1]:Draw()
assert(not m:enabled(gear.id) and not app.popups[1] and stopped == 2)
assert(m:retry(gear.id))
m:guard(gear.id, function() error("callback") end)()
assert(not m:enabled(gear.id) and stopped == 3 and #app.toastMessages == 5)
assert(m:retry(gear.id) and m:setEnabled(gear.id, false))
assert(not app.popups[1] and stopped == 4)
m:tick()
assert(ticks == 1 and otherTicks == 3)
m:shutdown()
files["profile1/PoB2-plugin-gear-advisor.txt"] = "on\nmalformed"
assert(not Manager.new(app, "profile1"):enabled(gear.id))
local bg=bundled[2]
assert(bg.id=="calc-fixes" and bg.autoStart and bg.default)
catalog={gear,bg}
local starts,stops=0,0
local loadModule=LoadModule
function LoadModule(name)
    if name~=bg.module then return loadModule(name) end
    return {init=function() starts=starts+1 end, shutdown=function() stops=stops+1 end, open=function() end}
end
local active=Manager.new(app,"profile3")
active:start()
active:start()
assert(starts==1 and not active.byId[gear.id].instance)
local page=active:show()
page.controls.toggle2.click()
assert(stops==1 and not Manager.new(app,"profile3"):enabled(bg.id))
page.controls.toggle2.click()
assert(starts==2 and active.byId[bg.id].instance)
app:ClosePopup()
active:shutdown()
assert(stops==2)
print("PASS: plugin catalog, profile switches, menu, failure isolation, retry and shutdown")
