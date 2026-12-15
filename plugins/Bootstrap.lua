#@ SimpleGraphic
-- Entry for the disposable runtime only. The upstream core is immutable.
-- Compile the 14 local adapters first. Reject an incompatible module before
-- exposing the user's profile or starting any version-specific callbacks.
local originalLoad, originalProtected = LoadModule, PLoadModule
local adapters = originalLoad("Adapter/Classes")
local ui = originalLoad("Adapter/Main")
adapters["Modules/Main"] = ui.transform
adapters.OriginalLaunch = function(source)
    local a = assert(source:find('local firstRunFile = io.open("first.run"',1,true))
    local b = assert(source:find('local xml = require("xml")',a,true))
    source = source:sub(1,a-1).."local firstRunFile = nil\n\t"..source:sub(b)
    return (source:gsub("Path of Building/", "PoB2-ZH/"))
end
local compiled = {}
for key, transform in pairs(adapters) do
    local name = key..".lua"
    local f = assert(io.open(name,"rb"))
    local source = f:read("*a")
    f:close()
    source = source:gsub("\r\n","\n"):gsub("^#@[^\n]*","")
    local patched = type(transform)=="string" and transform or transform(source)
    compiled[key] = assert(loadstring(patched, "@"..name))
end
local function keyOf(name) return (name:gsub("%.lua$","")) end
function LoadModule(name,...)
    local key=keyOf(name)
    if key=="UpdateCheck" or key=="UpdateApply" then error("Core updates are managed by PoB2-ZH") end
    if key=="Modules/Main" then
        ZhCN=originalLoad("ZhCN/zh")
        return ui.attach(compiled[key](...))
    end
    if compiled[key] then return compiled[key](...) end
    return originalLoad(name,...)
end
function PLoadModule(name,...)
    local key=keyOf(name)
    if compiled[key] or key=="UpdateCheck" or key=="UpdateApply" then
        return PCall(LoadModule,name,...)
    end
    return originalProtected(name,...)
end
compiled.OriginalLaunch()
local originalKey,originalFrame=launch.OnKeyDown,launch.OnFrame
function launch:OnKeyDown(key,...)
    if key=="F7" and ZhCN then ZhCN.switch() return end
    return originalKey(self,key,...)
end
function launch:CheckForUpdate(background)
    self.lastUpdateCheck=GetTime()
    if self.promptMsg or not ZhCN or not ZhCN.updates then return end
    if background then ZhCN.updates:check(true) else ZhCN.updates:show() end
end
function launch:ApplyUpdate() self:CheckForUpdate(false) end

local session=os.getenv("POB2_SESSION")
local frames=0
function launch:OnFrame()
    originalFrame(self)
    if session and frames<3 and not self.promptMsg and self.main and self.main.controls.words then
        frames=frames+1
        if frames==3 then
            local f=assert(io.open(session.."/ready","wb"))
            f:write("ready")
            f:close()
        end
    end
end
