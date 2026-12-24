-- SimpleGraphic 0.26.0 sends non-ASCII KE_CHAR events through NameForKey
-- (usually "?"). GLFW also exposes each committed Unicode code point in
-- its separate character-with-modifiers callback, just before KE_CHAR.
-- Observe only the current application window. Leave the actual character
-- and key callbacks, input method composition and shortcut handling intact.
local Input = {}

local function connect(onCommit)
    local ffi = require("ffi")
    if ffi.os ~= "OSX" and ffi.os ~= "Windows" then return end
    if not pcall(ffi.typeof, "pob2_zh_charmods") then
        ffi.cdef[[
            typedef void (*pob2_zh_charmods)(void*, unsigned int, int);
            void* glfwGetCurrentContext(void);
            pob2_zh_charmods glfwSetCharModsCallback(void*, pob2_zh_charmods);
        ]]
    end
    -- SimpleGraphic links GLFW into the Mac library and uses glfw3.dll on Windows.
    local glfw = ffi.os == "OSX" and ffi.C or ffi.load("glfw3.dll")
    local current, set = glfw.glfwGetCurrentContext, glfw.glfwSetCharModsCallback
    local window = current()
    if window == nil then return end
    local callback = ffi.cast("pob2_zh_charmods", onCommit)
    local previous = set(window, callback)
    if previous ~= nil then
        -- A host with an existing handler owns this callback. Do not replace it.
        set(window, previous)
        callback:free()
        return
    end
    return function()
        if glfw.glfwGetCurrentContext() ~= window then return end
        local installed = set(window, nil)
        if installed == callback then
            callback:free()
        elseif installed ~= nil then
            -- A later owner may have chained our callback. Leave it intact.
            set(window, installed)
        end
    end
end

local function searchFocused(app)
    if app.mode ~= "BUILD" then return false end
    local popup = app.popups[1]
    if popup then
        -- Only the top dialog can consume an IME character. Never forward
        -- the character to a tree field hidden behind a modal.
        local controls = type(popup) == "table" and popup.controls
        local db = controls and controls.notableDB
        local field = db and db.zhCraft and db.controls and db.controls.search
            or controls and controls.zhAugmentSearch
        return field and field.hasFocus or false
    end
    local build = app.modes and app.modes.BUILD
    if build and build.viewMode == "ITEMS" then
        local db = build.itemsTab and build.itemsTab.controls.uniqueDB
        local field = db and db.controls and db.controls.search
        return field and field.hasFocus
    end
    if build and build.viewMode == "CONFIG" then
        local field = build.configTab and build.configTab.controls.search
        return field and field.hasFocus
    end
    local tab = build and build.viewMode == "TREE" and build.treeTab
    return tab and tab.controls.treeSearch and tab.controls.treeSearch.hasFocus
end

function Input.attach(app, subscribe)
    local utf8 = require("lua-utf8")
    local pending, active = nil, true
    local ok, disconnect = pcall(subscribe or connect, function(_, code)
        -- Every committed character (including a literal '?') supersedes
        -- any previous one, even if the host consumed the previous event.
        pending = active and code >= 0x100 and code <= 0x10FFFF and
            (code < 0xD800 or code > 0xDFFF) and searchFocused(app) and code or nil
    end)
    if not ok or not disconnect then return end

    local original = app.OnChar
    local function receive(self, key, ...)
        local code = pending
        pending = nil
        if code and key == "?" and searchFocused(self) then key = utf8.char(code) end
        return original(self, key, ...)
    end
    app.OnChar = receive

    return {
        detach = function()
            if not disconnect then return end
            active = false
            if app.OnChar == receive then app.OnChar = original end
            disconnect()
            pending, disconnect = nil, nil
        end,
    }
end

return Input
