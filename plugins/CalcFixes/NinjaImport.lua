-- Character pages are browser views, not PoB share codes. Only a click should
-- open one. Leave /poe2/pob/<id> to the upstream BuildSiteTools downloader.
local M = {}

-- Accept copied UTF-8 names and their browser-escaped equivalents. Decode
-- once and rebuild the URL from plain path components, never the input URL.
local function name(part)
    if #part > 512 then return end
    local decoded = part:gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
    end)
    if decoded == "." or decoded == ".." or decoded:find("[^%w_.~%- #\128-\255]") then return end
    return (decoded:gsub("[^%w_.~%-]", function(c)
        return string.format("%%%02X", c:byte())
    end))
end

function M.parse(text)
    if type(text) ~= "string" or #text > 8192 then return end
    local url = text:match("^%s*(.-)%s*$")
    if url:find("%c") then return end
    url = url:gsub("^[Hh][Tt][Tt][Pp][Ss]?://", "")
    local host, path, suffix = url:match("^([^/]+)(/poe2/[^?#]*)(.*)$")
    if not host or host:lower() ~= "poe.ninja" then return end

    local league, account, character = path:match("^/poe2/builds/([%w_%-]+)/character/([^/]+)/([^/]+)/?$")
    local builds = league ~= nil
    if not builds then
        account, league, character = path:match("^/poe2/profile/([^/]+)/([%w_%-]+)/character/([^/]+)/?$")
        if not account then
            account, character = path:match("^/poe2/profile/([^/]+)/character/([^/]+)/?$")
        end
    end
    if not account then return end
    account, character = name(account), name(character)
    if not account or not character then return end

    local route = builds and "builds/" .. league .. "/character/" .. account
        or "profile/" .. account .. (league and "/" .. league or "") .. "/character"
    -- Drop search filters, tracking and fragments, preserving historical snapshots.
    local query = suffix:match("^%?([^#]*)") or ""
    local snapshot = ("&" .. query):match("&timemachine=([^&]+)")
    local keep = snapshot and snapshot:match("^[a-z]+%-%d%d?%d?$")
    return "https://poe.ninja/poe2/" .. route .. "/" .. character
        .. (keep and "?timemachine=" .. snapshot or "")
end

function M.match(text)
    return M.parse(text) ~= nil
end

function M.open(text)
    local url = M.parse(text)
    if not url then return false end
    OpenURL(url)
    return true
end

return M
