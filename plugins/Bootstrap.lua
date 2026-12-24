#@ SimpleGraphic
-- Entry for the disposable runtime only. The upstream core is immutable.
-- Compile the local adapters first. Reject an incompatible module before
-- exposing the user's profile or starting any version-specific callbacks.
local originalLoad, originalProtected = LoadModule, PLoadModule
local session=os.getenv("POB2_SESSION")
local hash=os.getenv("POB2_MODULE_HASH")
local signed=session and hash and hash~="" and os.getenv("POB2_ADDONS")=="1"
local guarded=signed or (session and os.getenv("POB2_MANAGED_ENGINE")=="1")
local function signal(name)
    local f=assert(io.open(session.."/"..name,"wb"))
    assert(f:write(name))
    assert(f:close())
end

local function boot()
-- The launcher verifies the full signed package on every start. Compile only
-- its in-memory snapshot, before any adapters or native tree data are loaded.
local compiled={}
local function keyOf(name) return (name:gsub("%.lua$","")) end
if signed then
    local f=assert(io.open(session.."/modules.bin","rb"))
    local bytes=f:read(5*1024*1024)
    local eof=not f:read(1)
    f:close()
    assert(eof and bytes and require("sha2").sha256(bytes)==hash,"Plugin snapshot mismatch")
    local pos=1
    while pos<=#bytes do
        local first,last,key,length=bytes:find("([%w_/]+) (%d+)\n",pos)
        assert(first==pos and not compiled[key] and (key:match("^Adapter/") or key:match("^ZhCN/")))
        pos=last+1
        length=assert(tonumber(length))
        assert(length>0 and last+length<=#bytes)
        compiled[key]=assert(loadstring(bytes:sub(pos,last+length),"@Plugins/"..key..".lua"))
        pos=pos+length
    end
end
local function module(name,...)
    local chunk=compiled[keyOf(name)]
    if chunk then return chunk(...) end
    return originalLoad(name,...)
end
local adapters = module("Adapter/Classes")
local ui = module("Adapter/Main")
adapters["Modules/Main"] = ui.transform
adapters.OriginalLaunch = function(source)
    local a = assert(source:find('local firstRunFile = io.open("first.run"',1,true))
    local b = assert(source:find('local xml = require("xml")',a,true))
    source = source:sub(1,a-1).."local firstRunFile = nil\n\t"..source:sub(b)
    return (source:gsub("Path of Building/", "PoB2-ZH/"))
end
for key, transform in pairs(adapters) do
    local name = key..".lua"
    local f = assert(io.open(name,"rb"))
    local source = f:read("*a")
    f:close()
    source = source:gsub("\r\n","\n"):gsub("^#@[^\n]*","")
    local patched = type(transform)=="string" and transform or transform(source)
    compiled[key] = assert(loadstring(patched, "@"..name))
end
function LoadModule(name,...)
    local key=keyOf(name)
    if key=="UpdateCheck" or key=="UpdateApply" then error("Core updates are managed by PoB2-ZH") end
    if key=="Modules/Main" then
        ZhCN=module("ZhCN/zh")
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

local function healthy(app)
    local manager=assert(app.pluginManager)
    assert(not manager.invalid and not app.zhGainsFailed and not app.zhTreeInputFailed)
    for _,entry in ipairs(manager.entries) do
        assert(entry.compatible and not entry.failed,entry.spec.id)
    end
    for _,id in ipairs({"calc-fixes","gear-advisor"}) do
        local entry=assert(manager.byId[id])
        assert(entry.compatible and not entry.failed)
        if entry.on and entry.spec.autoStart then
            assert(entry.instance and not entry.instance.unknown)
        else
            -- Check lazy and disabled modules without initializing them or
            -- changing their saved preferences.
            local instance=LoadModule(entry.spec.module)
            assert(type(instance)=="table" and type(instance.open)=="function")
        end
    end
end
local frames, failed=0, false
function launch:OnFrame()
    if failed then return end
    if guarded and frames<3 then
        if not pcall(originalFrame,self) or self.promptMsg then
            failed=true
            signal("failed")
            return
        end
    else
        originalFrame(self)
    end
    if session and frames<3 and not self.promptMsg and self.main and self.main.controls.words then
        frames=frames+1
        if frames==3 then
            if guarded and not pcall(healthy,self.main) then
                failed=true
                signal("failed")
            else
                signal("ready")
            end
        end
    end
end
end
if guarded then
    local ok=pcall(boot)
    if not ok then signal("failed") end
else
    boot()
end
