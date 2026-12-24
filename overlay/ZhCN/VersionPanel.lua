-- The launcher owns version selection and backups. Only fixed commands and
-- fixed responses may cross this boundary. No file paths come from the UI.
local panel={}
local replies={backup="backed-up",restore="restoring",rollback="rolling-back"}
local notes={
    backup="正在备份已保存的构筑…",
    restore="正在安排恢复…",
    rollback="正在安排回退…",
    ["backed-up"]="备份完成。可在此恢复最近一次手动备份。",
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

-- Only accept the launcher's bounded, read-only report. A matching number
-- never makes a Core directory eligible to run.
local function validVersion(v)
    if not v or #v>20 then return false end
    local x,y,z=v:match("^(%d+)%.(%d+)%.(%d+)$")
    return x and #x<=6 and #y<=6 and #z<=6
end
local function readCore(dir)
    local f=io.open(dir.."/core.txt","rb")
    if not f then return end
    local line=f:read(96)
    f:close()
    if not line or #line==96 then return end
    local status,declared,found,other=line:match("^(%a+) ([%d%.%-]+) ([%d%.%-]+) ([%d%.%-]+)%s*$")
    if not validVersion(declared) or (other~="-" and not validVersion(other)) then return end
    if status=="missing" or status=="invalid" then
        if found~="-" then return end
    elseif status=="same" or status=="changed" or status=="different" then
        if not validVersion(found) or (status=="different")~=(found~=declared) then return end
    else return end
    return {status=status,declared=declared,found=found,other=other~="-" and other or nil}
end
local function requesting(dir)
    local f=io.open(dir.."/core-request.txt","rb")
    if not f then return false end
    f:close()
    return true
end
local function requestCore(dir)
    if requesting(dir) then return true end
    local tmp=dir.."/core-request.tmp"
    local f=io.open(tmp,"wb")
    if not f then return false end
    local ok=f:write("probe")
    local closed=f:close()
    return ok and closed and os.rename(tmp,dir.."/core-request.txt")
end

-- Engine approval and download belong to the launcher, never the Lua UI.
local engineMessages={
    idle="只安装通过兼容测试的版本",
    checking="正在查找已签名的引擎适配包…",
    available="适配包已通过签名检查，可准备更新",
    downloading="正在下载原版文件",
    verifying="正在校验文件并准备独立运行目录…",
    staged="已备份，保存流派并重启后切换",
    missing="尚无适用于此版本的更新",
    invalid="签名或文件不匹配，未切换",
    network="检查或下载失败，可稍后重试",
    error="准备失败，请检查磁盘空间和权限",
    blocked="请先完成插件更新或版本切换",
    canceling="正在取消…",
    canceled="本次更新已取消，原版保持不变",
}
local function engineState(dir)
    local f=io.open(dir.."/engine.txt","rb")
    if not f then return end
    local line=f:read(72)
    f:close()
    if not line or #line==72 then return end
    local status,target,pct=line:match("^(%a+) ([%d%.%-]+) (%d+)%s*$")
    if not engineMessages[status] or tonumber(pct)>100 or (target~="-" and not validVersion(target)) then return end
    return {status=status,target=target,pct=pct}
end
local function engineRequest(dir,cmd)
    local path=dir.."/engine-request.txt"
    local probe=io.open(path,"rb")
    if probe then probe:close() return false end
    local tmp=dir.."/engine-request.tmp"
    local f=io.open(tmp,"wb")
    if not f then return false end
    local ok=f:write(cmd)
    local closed=f:close()
    return ok and closed and os.rename(tmp,path)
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
    local fallback=env("POB2_FALLBACK")=="true"
    local self={upstream="尚未查询上游版本"}
    local probe=session and env("POB2_CORE_PROBE")=="1"
    local core,coreSince,readCoreAt
    local function refreshCore()
        if not probe then return end
        core,coreSince,readCoreAt=nil,nil,nil
        if requestCore(session) then coreSince=GetTime() end
    end
    local function coreLine()
        if not probe then return "^8安装源 Core 未知 · 启动器未提供版本信息" end
        if coreSince then
            local now=GetTime()
            if not readCoreAt or now>=readCoreAt or now<coreSince then
                readCoreAt=now+150
                if not requesting(session) then
                    core,coreSince=readCore(session),nil
                elseif now<coreSince or now-coreSince>5000 then
                    coreSince=nil
                end
            end
            if coreSince then return "^8正在读取安装目录中的 Core…" end
        end
        if not core then return "^xFFAB60安装源 Core 读取失败 · 可重新检查" end
        local v=core.found
        if core.status=="missing" then v="缺少版本文件"
        elseif core.status=="invalid" then v="版本文件无效" end
        local hint
        if core.status=="different" or core.status=="changed" then hint="安装源已改动，未切换"
        elseif core.status~="same" then hint="请修复安装源"
        elseif v~=launch.versionNumber then hint="与运行版不同"
        elseif fallback then hint="已回退到可用版"
        elseif not core.other then hint="与运行版一致" end
        local other=core.other and ("  ·  另有 "..core.other) or ""
        local color=core.other or core.status~="same" or v~=launch.versionNumber or fallback
        return (color and "^xFFAB60" or "^xA7B2C4").."安装源 Core "..v..other..(hint and "  ·  "..hint or "  ·  未切换")
    end
    local pending,started,nextRead,scheduled
    local lastCheck,sequence=nil,0
    local supported=session and env("POB2_ADDONS")=="1"
    local engines=session and env("POB2_ENGINE_UPDATES")=="1"
    local engine,engineAt,sent,engineError
    local function readEngine()
        if not engines then return end
        local now=GetTime()
        if engineAt and now>=engineAt and now-engineAt<200 then return end
        engineAt=now
        if sent then
            local f=io.open(session.."/engine-request.txt","rb")
            if f then
                f:close()
                if now>=sent and now-sent<5000 then return end
                engineError=true
            end
            sent=nil
        end
        engine=engineState(session)
        return engine
    end
    local function engineBusy()
        readEngine()
        local st=engine and engine.status
        return sent or st=="checking" or st=="downloading" or st=="verifying" or st=="canceling" or st=="staged"
    end
    local function engineNote()
        readEngine()
        if not engines then return "^8请使用新版启动器管理引擎" end
        if engineError then return "^xFFAB60请求未完成，请重新打开更新管理" end
        if sent or not engine then return "^8正在读取引擎更新状态…" end
        local st=engine.status
        local msg=engineMessages[st]
        if st=="downloading" then msg=msg.."  "..engine.pct.."%" end
        return (st=="available" or st=="staged") and "^x84D6A5"..msg or "^xD7C599"..msg
    end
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
            self.upstream="上游查询超时，仍可查看本地版本"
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
        refreshCore()
        c.engine=label(21,function()
            return "^7正在运行的原版 "..launch.versionNumber.."    ·    中文客户端 "..client
        end)
        c.core=label(46,coreLine)
        c.latest=button(-178,73,108,"检查原版",function()
            if self:busy() then return end
            refreshCore()
            lastCheck=GetTime()
            self.upstream="正在查询 GitHub…"
            sequence=sequence+1
            local id=sequence
            local function finish(version,err)
                if sequence~=id or not lastCheck then return end
                lastCheck=nil
                if err or type(version)~="string" or not validVersion(version) then
                    self.upstream="上游查询失败，仍可查看本地版本"
                elseif newer(version,launch.versionNumber) then
                    self.upstream="上游 "..version.." · 高于当前运行版"
                elseif version==launch.versionNumber then
                    self.upstream="上游 "..version.." · 与运行版一致"
                else
                    self.upstream="上游 "..version.." · 低于运行版"
                end
            end
            if not pcall(request.latest,finish) then finish(nil,"network") end
        end)
        c.latest.tooltipText="重新读取本地 Core 版本并查询 GitHub 正式版。不会下载或切换引擎。"
        c.compatibility=label(78,function() poll() return "^xD7C599"..self.upstream end)
        c.compatibility.x=74
        c.engineHelp=button(-103,73,28,"?",function()
            local help={}
            local mac=env("POB_MAC_USER_DIR")~=nil
            -- Help remains available offline and during an upstream request.
            local function link(x,title,action)
                return new("ButtonControl"):ButtonControl(nil,{x,345,166,26},title,action)
            end
            help.active=label(24,c.engine.label)
            help.source=label(50,coreLine)
            help.remote=label(76,function() poll() return "^xD7C599"..self.upstream end)
            help.where=label(112,"^xE5C484为什么更新 Core 后版本没有变？")
            help.line1=label(137,"^7中文版运行已校验的独立副本。Core 是安装源，上游是公开正式版。")
            help.line2=label(161,"^7覆盖 Core 不会切换引擎，还可能导致重建失败。请勿修改 Runtime。")
            help.safe=label(196,"^xE5C484想保留中文插件和存档")
            help.line3=label(221,"^7保存流派，在原版引擎更新中检查适配包。准备完成后重启，失败自动回退。")
            help.line4=label(245,"^7已覆盖 Core 时，可将同版中文完整包安装到新目录，保留旧目录。")
            help.separate=label(280,"^xE5C484想先体验原版")
            help.line5=label(304,mac and "^7另装 Mac 原版并单独更新。请使用流派副本，Mac 版发布时间可能不同。"
                or "^7把原版便携包解压到独立目录，打开原版自行检查更新。请使用流派副本。")
            help.upstream=link(-180,mac and "Mac 原版发布页" or "原版发布页",function()
                OpenURL(mac and "https://github.com/stevschmid/PathOfBuilding-Mac/releases"
                    or "https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/latest")
            end)
            help.chinese=link(0,"中文发布页",function()
                OpenURL("https://gitee.com/seanqinrhonin/PathOfBuilding-PoE2-ZH/releases")
            end)
            help.close=link(180,"返回",function() main:ClosePopup() end)
            main:OpenPopup(632,393,"如何更新原版",help,nil,nil,"close")
        end)
        c.engineHelp.enabled=true
        c.engineHelp.tooltipText="查看版本区别、独立更新原版的方法，以及误改 Core 后的处理方式。"

        engineAt,engineError=nil,nil
        c.engineInfo=label(110,engineNote)
        c.engineInfo.x=75
        c.engineManage=button(-162,105,140,"原版引擎更新",function()
            local d={}
            local function action(cmd)
                if sent or not engines then return end
                engineError=not engineRequest(session,cmd)
                if not engineError then sent,engineAt=GetTime(),nil end
            end
            local function ready()
                poll()
                readAddons()
                return not engineBusy() and engine and not pending and not scheduled and not sentAt and not confirm
                    and (not state or (state.pending=="-1" and state.status~="checking"))
            end
            d.title=label(26,function()
                readEngine()
                local target=engine and engine.target~="-" and ("    →    "..engine.target) or ""
                return "^7正在运行 "..launch.versionNumber..target
            end)
            d.note=label(56,engineNote)
            d.explain=label(95,"^xE5C484先保存流派，再准备更新")
            d.desc=label(122,"^7检查适配包会核对签名。上游刚发布时，适配包可能尚未就绪。")
            d.files=label(148,"^7优先检查本机 Core 和下载缓存。缺少文件时支持断点续传。")
            d.commit=label(174,"^7安装到独立目录，备份已保存的流派。重启后切换，失败自动回退。")
            d.history=label(200,"^8需要返回旧版时，可在更新管理中选择回退整版。")
            d.check=button(-178,244,146,"检查适配包",function() action("check") end)
            d.check.enabled=ready
            d.apply=button(0,244,194,function()
                readEngine()
                if engine and engine.status=="staged" then return "撤销待切换的引擎" end
                if engineBusy() then return "取消任务" end
                return "下载并准备更新"
            end,function()
                if not engine then return end
                if engine.status=="staged" then action("discard")
                elseif engineBusy() then action("cancel")
                elseif engine.status=="available" then action("install") end
            end)
            d.apply.enabled=function()
                readEngine()
                return engine and not sent and engine.status~="canceling"
                    and (engineBusy() or (engine.status=="available" and ready()))
            end
            d.close=button(178,244,146,"返回",function() main:ClosePopup() end)
            d.close.enabled=true
            main:OpenPopup(570,294,"原版引擎更新",d,nil,nil,"close")
        end)
        c.engineManage.enabled=function() poll() return engines and not pending and not confirm and not scheduled end
        c.engineManage.tooltipText="检查原版与中文插件的适配包。只在你确认后准备更新。"
        readAt=nil
        local function addonReady()
            readAddons()
            return state and state.status~="disabled" and state.status~="checking"
                and not sentAt and not scheduled and not confirm and not engineBusy()
        end
        local function submit(action)
            if not addonReady() then return end
            writeError=not addonRequest(session,action)
            if not writeError then sentAt=GetTime() end
        end
        c.addonVersion=label(259,function()
            readAddons()
            if not state then return "^7功能插件包" end
            local current="^7功能插件包    ·    当前 "..addonLabel(state.current)
            if state.pending~="-1" then return current.."    ·    ^x84D6A5下次 "..addonLabel(state.pending) end
            if state.previous~="-1" then return current.."    ·    上版 "..addonLabel(state.previous) end
            return current
        end)
        c.addonStatus=label(284,function()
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
        c.addonCheck=button(-119,309,226,"检查并下载插件更新",function() submit("check") end)
        c.addonCheck.tooltipText="先查 Gitee 和 GitHub，必要时从 jsDelivr 获取签名包。\n下次启动时切换，不改动当前构筑或原版引擎。"
        local idle=c.addonCheck.enabled
        local function available()
            return idle() and addonReady() and state.pending=="-1"
        end
        c.addonCheck.enabled=available
        c.addonAuto=button(119,309,226,function()
            readAddons()
            return state and state.auto and "启动自动检查 · 已开启" or "启动自动检查 · 已关闭"
        end,function()
            if addonReady() then submit(state.auto and "manual" or "auto") end
        end)
        c.addonAuto.tooltipText="默认关闭。开启后在启动时自动检查并下载插件包。\n插件回退或恢复内置后暂停自动更新。"
        c.addonAuto.enabled=available
        c.addonUndo=button(-119,342,226,function()
            readAddons()
            return state and state.pending~="-1" and "撤销待应用的插件包" or "回退插件包"
        end,function() submit("undo") end)
        c.addonUndo.enabled=function()
            return idle() and addonReady() and (state.pending~="-1" or state.previous~="-1")
        end
        c.addonUndo.tooltipText="取消待应用的插件包，或下次启动时回退插件。\n不切换存档或原版引擎。"
        c.addonBuiltin=button(119,342,226,"恢复内置插件包",function() submit("builtin") end)
        c.addonBuiltin.enabled=function() return available() and state.current~="0" end
        c.addonBuiltin.tooltipText="下次启动时使用安装器附带的插件，并暂停自动更新。"

        c.profile=label(388,"^7存档与整版回退")
        c.backup=button(-158,415,148,"备份存档",function() send("backup") end)
        c.backup.tooltipText="仅备份默认 Builds 目录中已保存的构筑。\n请先保存当前编辑。"
        local function profileReady()
            return session~=nil and idle() and not scheduled and not confirm and not engineBusy()
        end
        local function canSwitch()
            readAddons()
            return profileReady() and not sentAt
                and (not state or (state.pending=="-1" and state.status~="checking"))
        end
        c.backup.enabled=profileReady
        c.restore=button(0,415,148,"恢复快照",function() confirm="restore" end)
        c.restore.tooltipText="下次启动时恢复最近一次手动备份。请先保存当前编辑。"
        c.restore.enabled=function() return canSwitch() and backup end
        c.rollback=button(158,415,148,"回退整版",function() confirm="rollback" end)
        c.rollback.tooltipText=previous and ("下次启动时切换至"..target.."。") or "暂无可回退的版本。"
        c.rollback.enabled=function() return canSwitch() and previous~=nil end
        c.message=label(453,function()
            poll()
            if confirm=="restore" then return "^xFFAB60确认下次启动恢复快照？快照后的更改不会出现在恢复版中。" end
            if confirm=="rollback" then return "^xFFAB60确认下次启动回退至"..target.."？请先保存当前构筑。" end
            if not session then return "^8请通过中文版启动器管理存档和版本。" end
            if state and state.pending~="-1" and not self.note then return "^8先应用或撤销插件包，再切换存档或整版。" end
            return "^xD7C599"..(self.note or "仅备份默认 Builds 目录中已保存的构筑。")
        end)
        local function confirming() return confirm~=nil end
        c.confirm=button(-158,489,148,function()
            return confirm=="restore" and "确认恢复" or "确认回退"
        end,function()
            if confirm then send(confirm) confirm=nil end
        end)
        c.confirm.shown=confirming
        c.confirm.enabled=function() return not self:busy() end
        c.cancel=button(0,489,148,"取消",function() confirm=nil end)
        c.cancel.shown=confirming
        c.cancel.enabled=true
        c.releases=button(-158,489,148,"中文发布页",function()
            OpenURL("https://gitee.com/seanqinrhonin/PathOfBuilding-PoE2-ZH/releases")
        end)
        c.releases.tooltipText="在浏览器打开 Gitee 中文发布页。请核对版本和摘要后再安装。"
        c.releases.shown=function() return not confirm end
        c.hint=label(493,"^8F7 切换语言")
        c.hint.x=0
        c.hint.shown=function() return not confirm end
        return confirming
    end
    return self
end
return panel
