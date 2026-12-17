-- Drive PoB's real popup and XML parser. No player files or clipboard access.
return function(load, output)
    local sync = LoadModule("Adapter/CalcFixes/LocalSync")
    local win = [[C:\Users\测试 玩家\Builds\武器大师.XML]]
    local mac = "/Users/测试 玩家/Builds/武器大师.xml"
    local pref = main.userPath .. "PoB2-local-sync.txt"
    local fixture = '<PathOfBuilding2><Build targetVersion="' .. liveTargetVersion .. '" level="64"/></PathOfBuilding2>'
    load(fixture)
    local full = assert(build:SaveDB("code"))
    local originalOpen, originalPaste = io.open, Paste
    local files, dataReads, callbacks = {}, 0, 0
    local paste, delivered, name, readOnly
    Paste = function() return paste end
    io.open = function(path, mode)
        if mode == "wb" then
            assert(path == pref, "Only the local path preference can be written")
            if readOnly then return end
            return {write=function(_, text) files[pref] = text; return true end, close=function() return true end}
        end
        assert(mode == "rb")
        if path ~= pref then
            assert(path == win or path == mac, "Unexpected file read")
            dataReads = dataReads + 1
        end
        if not files[path] then return end
        return {
            read=function(_, size)
                assert(type(size) == "number" and size <= 8*1024*1024 + 1)
                return files[path]:sub(1, size)
            end,
            close=function() return true end,
        }
    end
    local function open()
        local count = dataReads
        assert(not main.popups[1])
        local dialog = sync.open(build.importTab, function(xml, fileName)
            assert(not main.popups[1], "Local popup must close before confirmation")
            callbacks, delivered, name = callbacks + 1, xml, fileName
        end)
        assert(main.popups[1] == dialog)
        dialog:Draw({x=0,y=0,width=1600,height=960})
        assert(dataReads == count, "Opening or drawing may not read a save")
        return dialog.controls
    end
    local c = open()
    assert(not c.remember.state and c.path.buf == "" and not c.forget:IsEnabled())
    paste = ' "' .. win .. '"\r\n'
    c.paste:Click()
    assert(c.path.buf == win)
    c.remember.state = true
    c.cancel:Click()
    c.read:Click()
    assert(not main.popups[1] and not files[pref] and dataReads == 0 and callbacks == 0)

    c = open()
    local function reject(path)
        local count = callbacks
        c.path:SetText(path, true)
        c.read:Click()
        assert(main.popups[1] and callbacks == count and c.status.label ~= "")
    end
    for _, path in ipairs({"", "relative.xml", "https://example.test/build.xml", [[\\server\test.xml]],
                           [[C:\NUL.xml]], "C:/foo:bar.xml", "//server/file.xml", "/tmp/data.json",
                           "/tmp/\0.xml", win .. "\n" .. mac, "/tmp/../test.xml"}) do
        reject(path)
    end
    local originalFileName = build.dbFileName
    build.dbFileName = "c:/Users/测试 玩家/Builds/./武器大师.xml"
    reject(win)
    build.dbFileName = "/tmp/É.xml"
    reject("/tmp/e\204\129.xml")
    build.dbFileName = originalFileName
    local fetching = build.importTab.importCodeFetching
    build.importTab.importCodeFetching = true
    reject(mac)
    build.importTab.importCodeFetching = fetching
    assert(dataReads == 0)
    reject(mac) -- missing
    for _, bytes in ipairs({"", "<PathOfBuilding/>", "<PathOfBuilding2/>", fixture .. fixture,
            fixture:gsub('targetVersion="[^"]+"', 'targetVersion="0_0"'),
            fixture:sub(1,-5), fixture .. "\0", fixture:gsub("64", "\255"), string.rep("x", 8*1024*1024 + 1)}) do
        files[mac] = bytes
        reject(mac)
    end
    assert(not files[pref] and callbacks == 0)
    files[mac] = "\239\187\191" .. full
    c.path:SetText(mac, true)
    c.path.enterFunc()
    assert(callbacks == 1 and delivered == full and name == "武器大师" and not files[pref])

    c = open()
    files[win] = fixture
    local cursor, x, y = GetCursorPos, c.path:GetPos()
    GetCursorPos = function() return x + 4, y + 4 end
    c.path:OnKeyDown("RIGHTBUTTON")
    GetCursorPos = cursor
    assert(c.path.buf == win)
    c.remember.state = true
    c.read:Click()
    assert(callbacks == 2 and delivered == fixture and name == "武器大师" and files[pref] == win)
    c = open()
    assert(c.path.buf == win and c.remember.state and c.forget:IsEnabled())
    files[win] = full
    c.read:Click()
    assert(callbacks == 3 and delivered == full, "Each sync must read the latest bytes")
    c = open()
    readOnly = true
    paste = mac .. "\n" .. win
    c.paste:Click()
    assert(c.path.buf == "" and c.status.label ~= "")
    c.forget:Click()
    assert(files[pref] == win and c.status.label ~= "")
    readOnly = false
    c.forget:Click()
    assert(files[pref] == "" and not c.remember.state and c.path.buf == "")
    c.cancel:Click()
    io.open, Paste = originalOpen, originalPaste
    assert(build.importTab and build.characterLevel == 64)
    output("LOCAL_SYNC", "PoB2 XML, Unicode paths, manual reads, remember/forget, errors, cancellation")
end
