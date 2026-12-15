-- The launcher owns version selection and backups. Only fixed commands and
-- fixed responses may cross this boundary. No file paths come from the UI.
local panel={}
local replies={backup="backed-up",restore="restoring",rollback="rolling-back"}
local notes={
    backup="正在备份已保存的构筑…",
    restore="正在安排恢复…",
    rollback="正在安排回退…",
    ["backed-up"]="备份完成。可在此恢复最近的快照。",
    restoring="已安排恢复。请正常退出，下次启动时生效。",
    ["rolling-back"]="已安排回退。请正常退出，下次启动时生效。",
    error="操作未完成，请检查可用空间和目录权限。",
    timeout="启动器响应超时。请先核实结果，再重试。",
}
local function env(key)
    local value=os.getenv(key)
    return value and value~="" and value or nil
end
local function writeRequest(dir,action)
    if not dir or not replies[action] then return false end
    local response=dir.."/result.txt"
    local old=io.open(response,"rb")
    if old then
        old:close()
        if not os.remove(response) then return false end
    end
    -- The launcher must see the whole command in one read.
    local tmp=dir.."/request.tmp"
    local f=io.open(tmp,"wb")
    if not f then return false end
    local ok=f:write(action)
    local closed=f:close()
    return ok and closed and os.rename(tmp,dir.."/request.txt")
end

local function newer(remote,current)
    local function numbers(s)
        local a,b,c=s:match("^(%d+)%.(%d+)%.(%d+)$")
        return {tonumber(a),tonumber(b),tonumber(c)}
    end
    local a,b=numbers(remote),numbers(current)
    if not a[1] or not b[1] then return nil end
    for i=1,3 do
        if a[i]~=b[i] then return a[i]>b[i] end
    end
    return false
end

function panel.new(request)
    local session=env("POB2_SESSION")
    local previous=env("POB2_PREVIOUS")
    local backup=env("POB2_BACKUP")~=nil
    local plugin=env("POB2_PLUGIN") or "1.0.0"
    local target="上版"
    if previous and #previous<30 and (previous=="上一份存档" or previous:match("^%d+%.%d+%.%d+ / %d+%.%d+%.%d+$")) then
        target=previous
    end
    local self={upstream=env("POB2_FALLBACK")=="true" and "候选版本未通过，已保留可用版" or "当前组合已适配 · 原版未检查"}
    local pending,started,nextRead,scheduled
    local lastCheck,sequence=nil,0
    local function poll()
        local now=GetTime()
        if lastCheck and (now-lastCheck>=20000 or now<lastCheck) then
            sequence=sequence+1
            lastCheck=nil
            self.upstream="检查超时，继续使用当前版本"
        end
        if not pending then return end
        if now>=nextRead or now<started then
            nextRead=now+200
            local f=io.open(session.."/result.txt","rb")
            if f then
                local data=f:read(64)
                f:close()
                local result=data and data:match("^([%a%-]+)%s*$")
                if result=="error" or result==replies[pending] then
                    self.note=notes[result]
                    if result=="backed-up" then backup=true end
                    scheduled=result=="restoring" or result=="rolling-back"
                    pending=nil
                    return
                end
            end
        end
        if now-started>=60000 or now<started then
            pending=nil
            self.note=notes.timeout
        end
    end

    function self:busy()
        poll()
        return pending~=nil or lastCheck~=nil
    end

    function self:attach(c,label,button)
        local confirm
        local function send(action)
            if not session or self:busy() or scheduled then return end
            if not writeRequest(session,action) then self.note=notes.error return end
            pending,started,nextRead=action,GetTime(),0
            self.note=notes[action]
        end
        c.engine=label(26,function()
            return "^7原版 "..launch.versionNumber.."    ·    中文插件 "..plugin
        end)
        c.latest=button(-165,54,134,"检查原版",function()
            if self:busy() then return end
            lastCheck=GetTime()
            self.upstream="正在查询 GitHub…"
            sequence=sequence+1
            local id=sequence
            local function finish(version,err)
                if sequence~=id or not lastCheck then return end
                lastCheck=nil
                local remote=not err and version and newer(version,launch.versionNumber)
                if err or remote==nil or not version then
                    self.upstream="检查失败，继续使用当前版本"
                elseif remote then
                    self.upstream="原版 "..version.." 待适配，保留当前版"
                else
                    self.upstream="未发现新版，当前已适配"
                end
            end
            if not pcall(request.latest,finish) then finish(nil,"network") end
        end)
        c.latest.tooltipText="仅查询上游公开版本，不下载或替换原版。"
        c.compatibility=label(59,function() poll() return "^xD7C599"..self.upstream end)
        c.compatibility.x=75

        c.profile=label(244,"^7存档与版本")
        c.backup=button(-158,272,148,"备份存档",function() send("backup") end)
        c.backup.tooltipText="仅备份默认 Builds 目录中已保存的构筑。\n请先保存当前编辑。"
        local idle=c.backup.enabled
        local function available()
            return session~=nil and idle() and not scheduled and not confirm
        end
        c.backup.enabled=available
        c.restore=button(0,272,148,"恢复快照",function() confirm="restore" end)
        c.restore.tooltipText="下次启动时恢复最近的快照。请先保存当前编辑。"
        c.restore.enabled=function() return available() and backup end
        c.rollback=button(158,272,148,"回退上版",function() confirm="rollback" end)
        c.rollback.tooltipText=previous and ("下次启动时切换至"..target.."。") or "暂无可回退的版本。"
        c.rollback.enabled=function() return available() and previous~=nil end
        c.message=label(312,function()
            poll()
            if confirm=="restore" then return "^xFFAB60确认下次启动恢复快照？快照后的更改不会出现在恢复版中。" end
            if confirm=="rollback" then return "^xFFAB60确认下次启动回退至"..target.."？请先保存当前构筑。" end
            if not session then return "^8请通过中文版启动器管理存档和版本。" end
            return "^xD7C599"..(self.note or "仅备份默认 Builds 目录中已保存的构筑。")
        end)
        local function confirming() return confirm~=nil end
        c.confirm=button(-158,350,148,function()
            return confirm=="restore" and "确认恢复" or "确认回退"
        end,function()
            if confirm then send(confirm) confirm=nil end
        end)
        c.confirm.shown=confirming
        c.confirm.enabled=function() return not self:busy() end
        c.cancel=button(0,350,148,"取消",function() confirm=nil end)
        c.cancel.shown=confirming
        c.cancel.enabled=true
        c.releases=button(-158,350,148,"中文发布页",function()
            OpenURL("https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases")
        end)
        c.releases.tooltipText="在浏览器打开社区版发布页。请核对版本和摘要后再安装。"
        c.releases.shown=function() return not confirm end
        c.hint=label(354,"^8F7 切换语言")
        c.hint.x=0
        c.hint.shown=function() return not confirm end
        return confirming
    end
    return self
end
return panel
