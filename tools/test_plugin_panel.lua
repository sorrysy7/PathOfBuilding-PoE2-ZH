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
function LoadModule(id)
    if id=="ZhCN/WordRequest" then return {} end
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
    assert(not self.popups[1])
    for name,c in pairs(controls) do
        local x,y,cw,ch=unpack(c.rect)
        assert(y>=0 and y+ch<=h,name)
    end
    self.popups[1]={controls=controls}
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
print("PASS: plugin package controls, polling, queue, fallback, legacy launcher and F8")
