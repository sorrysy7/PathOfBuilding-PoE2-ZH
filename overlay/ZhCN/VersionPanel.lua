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

-- The plugin package is handled entirely by the launcher. Polling only while
-- the popup is visible lets an automatic check finish even if the user closes it.
local addonNotes={
    idle="功能插件一起更新，下次启动时生效。",
    checking="正在检查插件包，当前构筑不受影响。",
    staged="插件包已就绪。请保存构筑，退出后重新启动。",
    same="未发现更新的插件包。",
    missing="暂未发布匹配此版本的插件包。",
    network="未能完成插件检查，已保留当前插件包。",
    invalid="插件包校验未通过，已保留当前版本。",
    old="远端版本较旧，已保留当前插件包。",
    conflict="同一修订号的内容不同，已拒绝。",
    disk="操作失败，请检查可用空间和目录权限。",
    fallback="新插件包未通过启动检查，已回退并暂停自动更新。",
    restored="已恢复插件设置，自动更新已暂停。",
    disabled="当前版本不支持插件包更新。",
    paused="插件自动更新已暂停，可手动检查。",
}
local addonCommands={check=true,auto=true,manual=true,undo=true,builtin=true}
local function addonState(dir)
    local f=io.open(dir.."/plugins.txt","rb")
    if not f then return end
    local line=f:read(128)
    f:close()
    if not line or #line==128 then return end
    local current,previous,nextRev,auto,status=line:match("^(%d+) (%-?%d+) (%-?%d+) ([01]) (%a+)%s*$")
    if not status or not addonNotes[status] then return end
    local function revision(n)
        return n=="-1" or n=="0" or (#n<=10 and n:match("^[1-9]%d*$") and tonumber(n)<=2147483647)
    end
    if not revision(current) or not revision(previous) or not revision(nextRev) then return end
    return {current=current,previous=previous,pending=nextRev,auto=auto=="1",status=status}
end

local function addonLabel(n)
    return n=="0" and "内置" or "r"..n
end

local function addonRequest(dir,action)
    if not addonCommands[action] then return false end
    local dest=dir.."/plugins-request.txt"
    local existing=io.open(dest,"rb")
    if existing then existing:close() return false end
    local tmp=dir.."/plugins-request.tmp"
    local f=io.open(tmp,"wb")
    if not f then return false end
    local ok=f:write(action)
    local closed=f:close()
    return ok and closed and os.rename(tmp,dest)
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
    local client=env("POB2_PLUGIN") or "未知"
    local target="上版"
    if previous and #previous<30 and (previous=="上一份存档" or previous:match("^%d+%.%d+%.%d+ / %d+%.%d+%.%d+$")) then
        target=previous
    end
    local self={upstream=env("POB2_FALLBACK")=="true" and "候选版本未通过，已保留可用版" or "当前组合已适配 · 原版未检查"}
    local pending,started,nextRead,scheduled
    local lastCheck,sequence=nil,0
    local supported=session and env("POB2_ADDONS")=="1"
    local state,readAt,sentAt,writeError,missingSince
    local function readAddons()
        if not supported then return end
        local now=GetTime()
        if readAt and now>=readAt and now-readAt<200 then return end
        readAt=now
        state=addonState(session)
        if state then
            missingSince=nil
        elseif not missingSince or now<missingSince then
            missingSince=now
        end
        if sentAt and (now<sentAt or now-sentAt>=600) then
            local f=io.open(session.."/plugins-request.txt","rb")
            if not f then
                sentAt=nil
            else
                f:close()
                if now<sentAt or now-sentAt>=60000 then sentAt=nil writeError=true end
            end
        end
    end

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
        c.engine=label(24,function()
            return "^7原版 "..launch.versionNumber.."    ·    中文客户端 "..client
        end)
        c.latest=button(-165,49,134,"检查原版",function()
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
        c.compatibility=label(54,function() poll() return "^xD7C599"..self.upstream end)
        c.compatibility.x=75

        readAt=nil
        local function addonReady()
            readAddons()
            return state and state.status~="disabled" and state.status~="checking"
                and not sentAt and not scheduled and not confirm
        end
        local function submit(action)
            if not addonReady() then return end
            writeError=not addonRequest(session,action)
            if not writeError then sentAt=GetTime() end
        end
        c.addonVersion=label(199,function()
            readAddons()
            if not state then return "^7功能插件包" end
            local current="^7功能插件包    ·    当前 "..addonLabel(state.current)
            if state.pending~="-1" then return current.."    ·    ^x84D6A5下次 "..addonLabel(state.pending) end
            if state.previous~="-1" then return current.."    ·    上版 "..addonLabel(state.previous) end
            return current
        end)
        c.addonStatus=label(224,function()
            readAddons()
            if not supported then return "^8请使用支持插件更新的中文版启动器。" end
            if not state then
                if GetTime()-missingSince>5000 then return "^xFFAB60未收到插件包状态，请重新启动客户端。" end
                return "^8正在等待启动器提供插件包状态…"
            end
            if writeError then return "^xFFAB60"..addonNotes.disk end
            if sentAt then return "^xD7C599正在提交插件操作…" end
            if scheduled then return "^8已安排整版或存档切换，请先重新启动。" end
            if state.status=="paused" and state.auto then
                return "^xD7C599自动检查跳过了之前的版本，可手动检查并下载。"
            end
            if state.status=="restored" and state.pending~="-1" then
                return "^xD7C599已暂停自动更新。保存构筑，重启后回退插件包。"
            end
            return "^xD7C599"..addonNotes[state.status]
        end)
        c.addonCheck=button(-119,249,226,"检查并下载插件更新",function() submit("check") end)
        c.addonCheck.tooltipText="先查 Gitee 和 GitHub，必要时从 jsDelivr 获取签名包。\n下次启动时切换，不改动当前构筑或原版引擎。"
        local idle=c.addonCheck.enabled
        local function available()
            return idle() and addonReady() and state.pending=="-1"
        end
        c.addonCheck.enabled=available
        c.addonAuto=button(119,249,226,function()
            readAddons()
            return state and state.auto and "启动自动检查 · 已开启" or "启动自动检查 · 已关闭"
        end,function()
            if addonReady() then submit(state.auto and "manual" or "auto") end
        end)
        c.addonAuto.tooltipText="默认关闭。开启后在启动时自动检查并下载插件包。\n插件回退或恢复内置后暂停自动更新。"
        c.addonAuto.enabled=available
        c.addonUndo=button(-119,282,226,function()
            readAddons()
            return state and state.pending~="-1" and "撤销待应用的插件包" or "回退插件包"
        end,function() submit("undo") end)
        c.addonUndo.enabled=function()
            return idle() and addonReady() and (state.pending~="-1" or state.previous~="-1")
        end
        c.addonUndo.tooltipText="取消待应用的插件包，或下次启动时回退插件。\n不切换存档或原版引擎。"
        c.addonBuiltin=button(119,282,226,"恢复内置插件包",function() submit("builtin") end)
        c.addonBuiltin.enabled=function() return available() and state.current~="0" end
        c.addonBuiltin.tooltipText="下次启动时使用安装器附带的插件，并暂停自动更新。"

        c.profile=label(328,"^7存档与整版回退")
        c.backup=button(-158,355,148,"备份存档",function() send("backup") end)
        c.backup.tooltipText="仅备份默认 Builds 目录中已保存的构筑。\n请先保存当前编辑。"
        local function profileReady()
            return session~=nil and idle() and not scheduled and not confirm
        end
        local function canSwitch()
            readAddons()
            return profileReady() and not sentAt
                and (not state or (state.pending=="-1" and state.status~="checking"))
        end
        c.backup.enabled=profileReady
        c.restore=button(0,355,148,"恢复快照",function() confirm="restore" end)
        c.restore.tooltipText="下次启动时恢复最近的快照。请先保存当前编辑。"
        c.restore.enabled=function() return canSwitch() and backup end
        c.rollback=button(158,355,148,"回退整版",function() confirm="rollback" end)
        c.rollback.tooltipText=previous and ("下次启动时切换至"..target.."。") or "暂无可回退的版本。"
        c.rollback.enabled=function() return canSwitch() and previous~=nil end
        c.message=label(393,function()
            poll()
            if confirm=="restore" then return "^xFFAB60确认下次启动恢复快照？快照后的更改不会出现在恢复版中。" end
            if confirm=="rollback" then return "^xFFAB60确认下次启动回退至"..target.."？请先保存当前构筑。" end
            if not session then return "^8请通过中文版启动器管理存档和版本。" end
            if state and state.pending~="-1" and not self.note then return "^8先应用或撤销插件包，再切换存档或整版。" end
            return "^xD7C599"..(self.note or "仅备份默认 Builds 目录中已保存的构筑。")
        end)
        local function confirming() return confirm~=nil end
        c.confirm=button(-158,429,148,function()
            return confirm=="restore" and "确认恢复" or "确认回退"
        end,function()
            if confirm then send(confirm) confirm=nil end
        end)
        c.confirm.shown=confirming
        c.confirm.enabled=function() return not self:busy() end
        c.cancel=button(0,429,148,"取消",function() confirm=nil end)
        c.cancel.shown=confirming
        c.cancel.enabled=true
        c.releases=button(-158,429,148,"中文发布页",function()
            OpenURL("https://gitee.com/seanqinrhonin/PathOfBuilding-PoE2-ZH/releases")
        end)
        c.releases.tooltipText="在浏览器打开 Gitee 中文发布页。请核对版本和摘要后再安装。"
        c.releases.shown=function() return not confirm end
        c.hint=label(433,"^8F7 切换语言")
        c.hint.x=0
        c.hint.shown=function() return not confirm end
        return confirming
    end
    return self
end
return panel
