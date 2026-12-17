-- Read one user-selected original PoB2 save. The Import tab owns applying it.
local M = {}
local utf8 = require("lua-utf8")
local maxPath, maxBytes = 4096, 8 * 1024 * 1024

local function L(zh, en)
    return ZhCN.active and zh or en
end

local function clean(text)
    if not text or #text > maxPath or not utf8.isvalid(text) then return "" end
    text = text:match("^%s*(.-)%s*$")
    return text:match('^"(.*)"$') or text:match("^'(.*)'$") or text
end

local function fileName(path)
    -- Absolute drive or POSIX paths only. Exclude UNC, device names and ADS.
    if path:find("%c") then return end
    if path:match("^%a:[/\\]") then
        if path:sub(3):find('[:*?"<>|]') then return end
        for part in path:sub(4):gmatch("[^/\\]+") do
            local stem = part:upper():match("^([^.]*)"):gsub(" +$", "")
            if stem == "CON" or stem == "PRN" or stem == "AUX" or stem == "NUL"
                or stem:match("^COM%d$") or stem:match("^LPT%d$") then return end
        end
    elseif not path:match("^/[^/\\]") or path:find("\\", 1, true) then
        return
    end
    if path:find("[/\\]%.%.[/\\]") then return end
    return path:match("([^/\\]+)%.[Xx][Mm][Ll]$")
end

local function pathKey(path)
    local parts = {}
    for part in path:gmatch("[^/\\]+") do
        if part == ".." then
            table.remove(parts)
        elseif part ~= "." then
            parts[#parts+1] = part
        end
    end
    -- Finder and the application may use different Unicode normalization.
    local normalized = utf8.normalize_nfc(table.concat(parts, "/"))
    return utf8.fold(normalized)
end

local function read(path, limit)
    local f = io.open(path, "rb")
    if not f then return end
    local bytes = f:read(limit + 1)
    f:close()
    return bytes
end

local function writePreference(path, value)
    local f = io.open(path, "wb")
    if not f then return false end
    local ok = f:write(value)
    return f:close() and ok
end

-- Native imports tear down the current build before reading the tree. Reject
-- malformed documents and unknown versions before that point, for every route.
function M.parse(xml)
    local invalid = L("请使用完整的 PoB2 存档，检查文件是否损坏。", "Select a complete, valid PoB2 save.")
    if xml:find("%z") or not utf8.isvalid(xml) or not xml:find("<PathOfBuilding2", 1, true) then return nil, invalid end
    local ok, doc = pcall(common.xml.ParseXML, xml)
    if not ok or not doc or #doc ~= 1 or type(doc[1]) ~= "table" or doc[1].elem ~= "PathOfBuilding2" then
        return nil, invalid
    end
    local sections = {}
    local function checkSpec(node)
        local v = node.attrib and node.attrib.treeVersion
        return not v or treeVersions[v]
    end
    for _, node in ipairs(doc[1]) do
        if type(node) ~= "table" or not node.elem or sections[node.elem] then return nil, invalid end
        sections[node.elem] = node
        if node.elem == "Tree" then
            local count = 0
            for _, child in ipairs(node) do
                if type(child) == "table" and child.elem == "Spec" then
                    if not checkSpec(child) then
                        return nil, L("天赋树版本不兼容，请先更新原版引擎。", "Unknown passive tree version. Update PoB2 first.")
                    end
                    count = count + 1
                end
            end
            local active = tonumber(node.attrib.activeSpec or "1")
            if not active or active < 1 or active > count or active%1~=0 then return nil, invalid end
        elseif node.elem == "Spec" and not checkSpec(node) then
            return nil, invalid
        end
    end
    local build = sections.Build and sections.Build.attrib
    if not build then return nil, invalid end
    if build.targetVersion ~= liveTargetVersion then
        return nil, L("存档版本不符，请先用对应版本的原版 PoB2 打开并另存。",
            "Incompatible save. Open and save it in the matching PoB2 version first.")
    end
    return sections
end

local function readSave(path)
    local xml = read(path, maxBytes)
    if not xml then
        return nil, L("无法读取，请检查文件路径、文件内容和访问权限。", "Check the path, file contents and read permission.")
    elseif #xml > maxBytes then
        return nil, L("文件超过 8 MiB，请检查是否为角色存档。", "File exceeds 8 MiB. Check that this is a PoB2 save.")
    end
    xml = xml:gsub("^\239\187\191", "")
    local sections, err = M.parse(xml)
    if not sections then return nil, err end
    return xml
end

function M.open(tab, callback)
    local pref = main.userPath .. "PoB2-local-sync.txt"
    local saved = clean(read(pref, maxPath))
    if not fileName(saved) then saved = "" end
    local c, popup = {}
    local left = {"TOPLEFT", nil, "TOPLEFT"}
    local function label(y, text)
        return new("LabelControl"):LabelControl(left, {20, y, 0, 16}, "^7"..text)
    end
    local function warn(message)
        c.status.label = colorCodes.WARNING .. message
    end
    c.info = label(28, L("先在原版 PoB2 保存角色。仅在本机读取指定文件，不会上传。",
        "Save in PoB2 first. Only the selected file is read locally. No upload."))
    c.hint = label(52, L("Windows 右键复制路径，Mac 在访达选中文件后按 Option + Command + C。",
        "Right-click to copy as path on Windows or use Option + Cmd + C in Finder."))
    c.status = label(152, "")
    c.path = new("EditControl"):EditControl(left, {20, 80, 500, 26}, saved, nil, "%c", maxPath,
        function() c.status.label = "" end)
    c.path:SetPlaceholder(L("粘贴 .xml 存档的完整路径", "Full path to a .xml save"))
    c.path.pasteFilter = function(text)
        -- Don't let EditControl silently join a multi-file paste into one path.
        text = clean(text)
        if text == "" or text:find("%c") then
            c.path:SetText("", true)
            warn(L("请复制一个文件的完整路径。", "Copy the path to one file."))
            return ""
        end
        return text
    end
    c.paste = new("ButtonControl"):ButtonControl(left, {530, 80, 110, 26},
        L("粘贴路径", "Paste path"), function()
            local text = c.path.pasteFilter(Paste())
            if text ~= "" then c.path:SetText(text, true) end
        end)
    c.remember = new("CheckBoxControl"):CheckBoxControl(left, {20, 118, 18},
        L("记住此路径", "Remember this path"), nil,
        L("读取成功后仅将路径保存在当前档案。下次仍需手动读取。",
            "Store the path in this profile after a successful read. Always read manually."), saved ~= "")
    c.remember.labelRight = true
    local prefError = L("无法保存路径设置，请检查档案目录权限。", "Cannot save this preference. Check profile permissions.")
    c.forget = new("ButtonControl"):ButtonControl(left, {492, 116, 148, 22},
        L("清除已记路径", "Forget path"), function()
            if not writePreference(pref, "") then return warn(prefError) end
            if c.path.buf == saved then c.path:SetText("", true) end
            saved, c.remember.state, c.status.label = "", false, ""
        end)
    c.forget.enabled = function() return saved ~= "" end
    c.cancel = new("ButtonControl"):ButtonControl(nil, {70, 184, 120, 26},
        L("取消", "Cancel"), function() main:ClosePopup() end)
    c.read = new("ButtonControl"):ButtonControl(nil, {-70, 184, 120, 26},
        L("读取存档", "Read save"), function()
            if main.popups[1] ~= popup then return end
            if not tab.build.savers or tab.build.importTab ~= tab or tab.importCodeFetching then
                return warn(L("导入状态已变化，请关闭后重试。", "Import state changed. Close and try again."))
            end
            local path = clean(c.path.buf)
            local name = fileName(path)
            if not name then return warn(L("请粘贴一个本地 .xml 文件的完整路径。", "Paste the full path to one local .xml file.")) end
            if tab.build.dbFileName and pathKey(path) == pathKey(tab.build.dbFileName) then
                return warn(L("这是当前打开的存档。请另存副本后再同步，避免覆盖原文件。",
                    "This save is already open. Save a copy before syncing."))
            end
            local xml, err = readSave(path)
            if not xml then return warn(err) end
            local nextPath = c.remember.state and path or ""
            if nextPath ~= saved and not writePreference(pref, nextPath) then
                table.insert(main.toastMessages, prefError)
            end
            main:ClosePopup()
            callback(xml, name)
        end)
    c.path.enterFunc = function() c.read:Click() end
    local manager, id = main.pluginManager, "character-sync"
    local entry = manager and manager.byId[id]
    local title = L("从本地存档同步", "Sync from a local save")
    if entry and entry.instance then
        popup = manager:popup(id, 660, 228, title, c, "read", "path", "cancel")
    else
        popup = main:OpenPopup(660, 228, title, c, "read", "path", "cancel")
    end
    return popup
end

return M
