-- Run as a separate LuaJIT process. Session files and the clock are in memory.
local panel=dofile("overlay/ZhCN/VersionPanel.lua")
local manager=dofile("plugins/Manager.lua")
local epoch,files,writeOK=0,{},true
local env={POB2_ADDONS="1",POB2_SESSION="session",POB2_PREVIOUS="0.26.0 / 1.6.0",POB2_BACKUP="yes"}
local status="session/plugins.txt"
local command="session/plugins-request.txt"
function GetTime() return epoch end
function os.getenv(key) return env[key] end
function io.open(name,mode)
    assert(name:match("^session/[%a%-]+%.[%a]+$"),name)
    if mode=="rb" then
        if not files[name] then return end
    else
        assert(mode=="wb" and name:match("%.tmp$"),name)
        if not writeOK then return end
    end
    return {read=function(_,max) return files[name]:sub(1,max) end,
        write=function(_,data) files[name]=data return true end, close=function() return true end}
end
function os.rename(from,to)
    assert(files[from] and not files[to])
    files[to],files[from]=files[from],nil
    return true
end
local request={}
function LoadModule(id)
    if id=="ZhCN/WordRequest" then return request end
    if id=="ZhCN/VersionPanel" then return panel end
    if id=="ZhCN/WordPack" then
        return {read=function() end,parse=function() end,open=function()
            return {mode="manual",latest={rev=0}}
        end}
    end
    if id=="Adapter/Catalog" then return dofile("plugins/Catalog.lua") end
    error(id)
end
function new(name)
    return {[name]=function(_,_,rect,label,click) return {rect=rect,label=label,click=click} end}
end
local words=dofile("overlay/ZhCN/WordUpdate.lua")
main={popups={}}
function main:OpenPopup(w,h,_,controls)
    assert(not self.popups[1] or controls.upstream or (controls.check and controls.apply and controls.commit))
    for name,c in pairs(controls) do
        local x,y,cw,ch=unpack(c.rect)
        assert(y>=0 and y+ch<=h,name)
    end
    table.insert(self.popups,1,{controls=controls})
    return self.popups[1]
end
function main:ClosePopup() table.remove(self.popups,1) end
ZhCN={active=true}
launch={versionNumber="0.26.0",CheckForUpdate=function(_,background)
    assert(background==false)
    ZhCN.updates:show()
end}
local function open()
    main:ClosePopup()
    ZhCN.updates=words.new()
    ZhCN.updates:show()
    return main.popups[1].controls
end
local function change(line)
    files[status]=line
    files[command]=nil
    epoch=epoch+800
end
local function click(c,action)
    assert(c.enabled())
    c.click()
    assert(files[command]==action and not c.enabled(),action)
end

-- F8 and the original update path converge on one manager.
ZhCN.updates=words.new()
local menu=manager.new(main):show()
menu.controls.addonUpdates.click()
local c=main.popups[1].controls
assert(not c.addonCheck.enabled() and c.check.enabled())
epoch=epoch+6000
assert(c.addonStatus.label():find("重新启动") and c.close.enabled)
change("0 -1 -1 0 idle\n")
assert(c.addonVersion.label():find("当前 内置"))
assert(not c.addonBuiltin.enabled() and not c.addonUndo.enabled())
assert(c.addonAuto.label():find("已关闭"))
click(c.addonAuto,"auto")
change("0 -1 -1 1 idle")
assert(c.addonAuto.label():find("已开启"))
click(c.addonAuto,"manual")
change("0 -1 -1 0 idle")
click(c.addonCheck,"check")
assert(not files["session/request.txt"])
change("0 -1 -1 0 checking")
assert(not c.addonCheck.enabled() and c.addonStatus.label():find("正在检查"))
c.close.click()
change("0 -1 12 0 staged")
ZhCN.updates:show()
c=main.popups[1].controls
assert(c.addonVersion.label():find("下次 r12") and c.addonUndo.label():find("撤销"))
assert(not c.addonCheck.enabled() and not c.rollback.enabled() and c.backup.enabled())
click(c.addonUndo,"undo")
change("12 0 -1 0 idle")
assert(c.addonVersion.label():find("上版 内置") and c.addonUndo.label():find("回退"))
click(c.addonUndo,"undo")
change("12 0 0 0 restored")
assert(c.addonVersion.label():find("下次 内置") and not c.addonBuiltin.enabled())
change("13 12 -1 0 idle")
click(c.addonBuiltin,"builtin")
change("13 12 0 0 restored")
assert(c.addonVersion.label():find("下次 内置"))
change("12 0 -1 1 paused")
assert(c.addonAuto.label():find("已开启") and c.addonStatus.label():find("跳过"))
change("12 0 -1 0 fallback")
assert(c.addonStatus.label():find("暂停") and c.addonCheck.enabled())
for _,bad in ipairs({"", "2147483648 0 0 0 idle", "-1 0 0 0 idle","1 -2 -1 0 same","1 -1 0 2 idle","0 -1 -1 0 injected",
                      "1 -1 -1 0 same\nextra","1 -1 -1 0 idle"..string.rep(" ",160)}) do
    change(bad)
    assert(not c.addonCheck.enabled() and not c.addonAuto.enabled() and not c.addonUndo.enabled())
end
change("0 -1 -1 0 disabled")
assert(not c.addonCheck.enabled() and c.check.enabled())
change("0 -1 -1 0 idle")
writeOK=false
c.addonCheck.click()
assert(not files[command] and c.addonStatus.label():find("失败"))
writeOK=true
files[command]="auto"
c.addonCheck.click()
assert(files[command]=="auto")
change("0 -1 -1 0 idle")
assert(c.rollback.enabled())
c.rollback.click()
assert(not c.addonCheck.enabled() and c.confirm.shown())
c.cancel.click()
assert(c.addonCheck.enabled())
env.POB2_ADDONS=nil
c=open()
assert(not c.addonCheck.enabled() and c.check.enabled() and c.backup.enabled())
assert(c.addonStatus.label():find("启动器"))
-- A different installation manifest must never replace the running number,
-- even if the remote release has advanced yet again or the network is down.
assert(c.core.label():find("未知"))
env.POB2_CORE_PROBE="1"
local ticket="session/core-request.txt"
local function report(text)
    assert(files[ticket]=="probe")
    files[ticket]=nil
    files["session/core.txt"]=text
    epoch=epoch+250
    return c.core.label()
end
local url
function OpenURL(location) url=location end
local callback
request.latest=function(cb) callback=cb end
c=open()
assert(c.core.label():find("正在读取"))
assert(report("same 0.26.0 0.26.0 -\n"):find("与运行版一致"))
c.latest.click()
assert(not c.latest.enabled() and c.engineHelp.enabled)
assert(report("different 0.26.0 0.27.0 -\n"):find("Core 0.27.0",1,true))
assert(c.core.label():find("未切换") and c.engine.label():find("0.26.0",1,true))
callback("0.28.0")
assert(c.compatibility.label():find("0.28.0",1,true) and c.latest.enabled())
c.engineHelp.click()
local help=main.popups[1].controls
assert(help.source.label():find("0.27.0",1,true) and help.line5.label:find("独立目录"))
help.upstream.click()
assert(url:find("PathOfBuildingCommunity/PathOfBuilding-PoE2/releases",1,true))
help.chinese.click()
assert(url:find("https://gitee.com/",1,true)==1)
help.close.click()
assert(main.popups[1].controls==c)
c.latest.click()
assert(report("same 0.26.0 0.26.0 0.27.0"):find("另有 0.27.0",1,true))
callback(nil,"network")
assert(c.compatibility.label():find("失败") and c.core.label():find("未切换"))
c.latest.click()
local stale=callback
epoch=epoch+21000
assert(c.compatibility.label():find("超时") and c.core.label():find("读取失败"))
c.latest.click()
assert(report("changed 0.26.0 0.26.0 -"):find("已改动"))
stale("0.26.0")
assert(not c.latest.enabled())
callback("0.26.0")
assert(c.compatibility.label():find("与运行版一致"))
for _,bad in ipairs({"different 0.26.0 0.26.0 -","same 0.26.0 0.27.0 -","invalid xx 0.9.1 -","same 0.26.0 0.26.0 -\nspoof","same 0.26.0 0.26.0 "..string.rep("1",120)}) do
    c.latest.click()
    assert(report(bad):find("读取失败"))
    callback("1.xx")
    assert(c.compatibility.label():find("失败"))
end
env.POB_MAC_USER_DIR="profile"
c.latest.click()
assert(report("missing 0.26.0 - -"):find("缺少版本文件"))
c.engineHelp.click()
help=main.popups[1].controls
help.upstream.click()
assert(url=="https://github.com/stevschmid/PathOfBuilding-Mac/releases")
help.close.click()
callback("0.27.0")
assert(c.latest.enabled() and launch.versionNumber=="0.26.0")
assert(not files["session/request.txt"] and not files[command])
print("PASS: local Core vs active runtime vs GitHub, independent refresh, timeouts and platform help")
print("PASS: plugin package controls, polling, queue, fallback, legacy launcher and F8")

-- A legacy launcher can inspect Core but cannot request an engine install.
assert(not c.engineManage.enabled() and c.engineInfo.label():find("新版启动器"))
env.POB2_CORE_PROBE=nil
env.POB2_ADDONS="1"
env.POB2_ENGINE_UPDATES="1"
launch.versionNumber="0.28.0"
local engineStatus="session/engine.txt"
local engineCommand="session/engine-request.txt"
local profileCommand="session/request.txt"
local function engineReply(msg)
    files[engineCommand]=nil
    files[engineStatus]=msg
    epoch=epoch+250
end
local function manage()
    assert(c.engineManage.enabled())
    c.engineManage.click()
    local d=main.popups[1].controls
    assert(main.popups[2].controls==c and d.title.label():find("0.28.0",1,true))
    return d
end
local function engineClick(b,cmd)
    assert(b.enabled(),cmd)
    b.click()
    assert(files[engineCommand]==cmd and not b.enabled(),cmd)
    assert(not files["session/engine-request.tmp"] and not files[profileCommand] and not files[command])
end
local function locked()
    assert(not c.addonCheck.enabled() and not c.addonAuto.enabled())
    assert(not c.addonBuiltin.enabled() and not c.addonUndo.enabled())
    assert(not c.backup.enabled() and not c.restore.enabled() and not c.rollback.enabled())
end
change("13 12 -1 0 idle")
c=open()
local d=manage()
assert(not d.check.enabled() and not d.apply.enabled() and d.note.label():find("正在读取"))
for _,bad in ipairs({"", "available 0.28.1 101", "checking 0.28 -1", "staged 0.28.1 100\nextra",
                      "injected 0.28.1 100", "available 0.28.xx 0", "available 0.28.1 0"..string.rep(" ",72)}) do
    engineReply(bad)
    assert(not d.check.enabled() and not d.apply.enabled() and not files[engineCommand],bad)
end
engineReply("idle - 0\n")
assert(d.check.enabled() and not d.apply.enabled())
engineClick(d.check,"check")
locked()
engineReply("checking - 0")
assert(not d.check.enabled() and d.note.label():find("正在查找"))
locked()
engineReply("available 0.28.1 0")
assert(d.title.label():find("0.28.1",1,true) and d.note.label():find("通过签名检查"))
assert(d.apply.label():find("下载并准备") and d.check.enabled())
engineClick(d.apply,"install")
locked()
engineReply("downloading 0.28.1 42")
assert(d.note.label():find("42%",1,true) and d.apply.label():find("取消任务"))
locked()
engineClick(d.apply,"cancel")
engineReply("canceling 0.28.1 0")
assert(d.note.label():find("正在取消") and not d.apply.enabled() and not d.check.enabled())
locked()
engineReply("canceled 0.28.1 0")
assert(d.note.label():find("已取消") and not d.apply.enabled() and d.check.enabled())
assert(c.addonCheck.enabled() and c.restore.enabled() and c.rollback.enabled())

-- Closing the dialog does not abort the job or release the launcher locks.
engineClick(d.check,"check")
engineReply("available 0.28.1 0")
engineClick(d.apply,"install")
engineReply("verifying 0.28.1 100")
assert(d.note.label():find("正在校验"))
d.close.click()
assert(main.popups[1].controls==c)
locked()
engineReply("staged 0.28.1 0")
assert(c.engineInfo.label():find("重启后切换") and launch.versionNumber=="0.28.0")
locked()
d=manage()
assert(not d.check.enabled() and d.apply.label():find("撤销"))
engineClick(d.apply,"discard")
engineReply("canceled - 0")
assert(not d.title.label():find("0.28.1",1,true))
assert(not d.apply.enabled() and d.check.enabled() and c.addonUndo.enabled() and c.backup.enabled())
d.close.click()

-- A plugin request locks engine installation before the launcher even
-- acknowledges it. A staged plugin remains exclusive until discarded.
engineReply("available 0.28.1 0")
click(c.addonCheck,"check")
d=manage()
assert(not d.check.enabled() and not d.apply.enabled())
change("13 12 -1 0 checking")
assert(not d.check.enabled() and not d.apply.enabled())
change("13 12 14 0 staged")
assert(not d.check.enabled() and not d.apply.enabled() and not c.rollback.enabled())
d.close.click()
click(c.addonUndo,"undo")
change("13 12 -1 0 idle")
d=manage()
assert(d.check.enabled() and d.apply.enabled())
for code,hint in pairs({missing="尚无",network="失败",invalid="不匹配",blocked="先完成",error="准备失败"}) do
    engineReply(code.." - 0")
    assert(d.note.label():find(hint) and not d.apply.enabled() and d.check.enabled(),code)
end
writeOK=false
d.check.click()
assert(not files[engineCommand] and d.note.label():find("请求未完成"))
writeOK=true
engineClick(d.check,"check")
epoch=epoch+5100
assert(d.note.label():find("请求未完成") and files[engineCommand]=="check")
d.check.click()
assert(files[engineCommand]=="check")
d.close.click()
engineReply("available 0.28.1 0")

-- A confirm prompt, an unanswered request and a successful scheduled
-- switch must all exclude engine jobs, even between launcher polls.
for action,reply in pairs({rollback="rolling-back",restore="restoring"}) do
    c=open()
    d=manage()
    assert(d.check.enabled() and d.apply.enabled())
    d.close.click()
    assert(c[action].enabled())
    c[action].click()
    assert(c.confirm.shown() and not c.engineManage.enabled())
    c.cancel.click()
    assert(c.engineManage.enabled())
    c[action].click()
    c.confirm.click()
    assert(files[profileCommand]==action and not c.engineManage.enabled(),action)
    assert(not d.check.enabled() and not d.apply.enabled())
    files[profileCommand],files["session/result.txt"]=nil,reply
    epoch=epoch+250
    assert(not c.engineManage.enabled() and not c.addonCheck.enabled())
    assert(not d.check.enabled() and not d.apply.enabled() and c.message.label():find("已安排"))
    files["session/result.txt"]=nil
end
assert(not files[engineCommand] and not files[command] and not files[profileCommand])
print("PASS: engine checks, install, progress, cancel, staged rollback, request errors and cross-update locks")
