-- Public PoE2DB character snapshots only. A WeGame share is a hint for
-- the converter button, never a request parameter or a download target.
local M = {}
local converter = "https://poe2db.tw/cn/account"
local publicPage = "https://poe2db.tw/cn/qq_build?name="
local maxPage = 2 * 1024 * 1024

-- Return the UI route and its canonical URL. Build the outgoing URL from
-- scratch, keeping only a single character name (raw UTF-8 or escaped).
function M.match(text)
    if type(text) ~= "string" or #text > 2048 then return end
    local host, path = text:match("^%s*https://([%w%.%-]+)(/%S+)%s*$")
    if not host then return end
    host = host:lower()
    if (host == "www.wegame.com.cn" or host == "wegame.com.cn")
        and path:match("^/helper/poe2/#/share/[%w_%-]+$") then
        return "wegame", converter
    end
    if host ~= "poe2db.tw" then return end
    local name = path:match("^/%a%a/qq_build%?name=(.+)$")
    if not name then return end
    name = name:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
    if #name > 128 or name:find("[^%w_%-\128-\255]") then return end
    name = name:gsub("[\128-\255]", function(b) return ("%%%02X"):format(b:byte()) end)
    return "poe2db", publicPage .. name
end

-- Extract only the code field. Leave decompression, XML parsing, and the
-- choice of import mode to the same PoB controls used for a pasted code.
function M.parse(html)
    if type(html) ~= "string" or #html > maxPage then return nil, "invalid" end
    for tag in html:gmatch("<input%s[^<>]*>") do
        if tag:match([[%sid%s*=%s*(["'])pobCode%1]]) then
            local _, code = tag:match([[%svalue%s*=%s*(["'])([%w%+/_%-]+=?=?)%1]])
            if code and #code >= 32 and #code <= 262144 and #code % 4 ~= 1 then return code end
            break
        end
    end
    return nil, "missing"
end

-- The generic DownloadPage follows redirects and can disable TLS checks.
-- Use a fresh read-only handle, as in the signed update downloader.
local script = [[
    local url, limit, ca, proxy, protocol = ...
    local curl = require("lcurl.safe")
    local easy = assert(curl.easy())
    assert(easy:setopt_url(url))
    assert(easy:setopt(curl.OPT_USERAGENT, "PoB2-ZH/Import"))
    assert(easy:setopt(curl.OPT_SSL_VERIFYPEER, 1))
    assert(easy:setopt(curl.OPT_SSL_VERIFYHOST, 2))
    assert(easy:setopt(curl.OPT_FOLLOWLOCATION, 0))
    assert(easy:setopt(curl.OPT_CONNECTTIMEOUT, 5))
    assert(easy:setopt(curl.OPT_TIMEOUT, 15))
    if ca then assert(easy:setopt(curl.OPT_CAINFO, ca)) end
    if proxy then assert(easy:setopt(curl.OPT_PROXY, proxy)) end
    if protocol then assert(easy:setopt(curl.OPT_IPRESOLVE, protocol)) end
    local chunks, size = {}, 0
    assert(easy:setopt_writefunction(function(chunk)
        size = size + #chunk
        if size > limit then return false end
        chunks[#chunks + 1] = chunk
        return true
    end))
    local ok = easy:perform()
    local status = easy:getinfo(curl.INFO_RESPONSE_CODE)
    easy:close()
    if not ok or size > limit or status ~= 200 then return "", "network" end
    return table.concat(chunks)
]]

-- Use the BuildSiteTools.DownloadBuild callback signature. Errors never
-- echo the pasted input or remote HTML into a status label.
function M.download(text, callback)
    local kind, url = M.match(text)
    local function fail()
        callback(false, ZhCN and ZhCN.active and "请在编年史复制 PoB Code"
            or "Copy the PoB Code from PoE2DB", url)
    end
    -- The native LaunchSubScript implementation reads its arguments from
    -- the main Lua state and can crash inside a coroutine, even under pcall.
    -- Normal UI buttons run on the main thread. Fall back to pasting a code
    -- if a caller ever invokes this from a worker.
    if kind ~= "poe2db" or coroutine.running() then return fail() end
    local ca = os.getenv("POB_MAC_USER_DIR") and os.getenv("SSL_CERT_FILE") or nil
    local ok, id = pcall(LaunchSubScript, script, "", "", url, maxPage, ca, launch.proxyURL, launch.connectionProtocol)
    if not ok or not id then return fail() end
    launch.subScripts[id] = { type = "DOWNLOAD", callback = function(html, err)
        local code = not err and M.parse(html)
        if not code then return fail() end
        callback(true, code, url)
    end }
end

return M
