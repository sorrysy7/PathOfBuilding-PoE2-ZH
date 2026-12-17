-- Run from the repository root with LuaJIT. No web access or user files.
local cn = dofile("plugins/CalcFixes/CnImport.lua")
local page = "https://poe2db.tw/cn/qq_build?name="
local named = page .. "%E6%B5%8B%E8%AF%95_01"
local share = "https://www.wegame.com.cn/helper/poe2/#/share/example_1-2"
local route, url = cn.match(share)
assert(route == "wegame" and url == "https://poe2db.tw/cn/account")
for _, text in ipairs({named, "  " .. page .. "测试_01\r\n", "https://PoE2DB.tw/us/qq_build?name=%e6%b5%8b试_01"}) do
    route, url = cn.match(text)
    assert(route == "poe2db" and url == named)
end

local calls = 0
function LaunchSubScript()
    calls = calls + 1
end
launch = { subScripts = {}, noSSL = true }
ZhCN = { active = true }
local function blocked(text)
    local rejected = 0
    cn.download(text, function(ok, reason)
        assert(not ok and reason:find("PoB Code", 1, true))
        rejected = rejected + 1
    end)
    assert(rejected == 1 and calls == 0)
end
blocked(share)
assert(coroutine.resume(coroutine.create(function() blocked(named) end)))
assert(not cn.match(nil))
for _, text in ipairs({
    "", page, "http://poe2db.tw/cn/qq_build?name=a",
    "https://poe2db.tw.fake/cn/qq_build?name=a", "https://poe2db.tw@fake/cn/qq_build?name=a",
    "https://poe2db.tw/pob/example", "https://poe2db.tw/cn/account", share .. "?private=1",
    page .. "a&name=b", page .. "a%26name=b", page .. "a%0D%0A", page .. "a%00",
    page .. "%zz", page .. "../x", page .. "%2f", page .. "%252f", page .. ("a"):rep(3000)
}) do
    assert(not cn.match(text))
    blocked(text)
end

-- A zlib-compressed synthetic <PathOfBuilding2> with a level 1 Build.
local code = "eJyzCUgsyfBPcyrNzEnJzEs3srMBMxVyUstSc2yVDJX07Wz00dUAAOqMEes="
local html = '<input id="other" value="ignored"><input id="pobCode" class="form-control" value="' .. code .. '" readonly="">'
assert(cn.parse(html) == code)
assert(cn.parse("<input value = '" .. code .. "'\n id='pobCode'>") == code)
assert(not cn.parse('<input data-id="pobCode" value="' .. code .. '">'))
assert(not cn.parse('<input id="pobCode"><input value="' .. code .. '">'))
assert(not cn.parse('<input id="pobCode" value="https://example.org/">'))
assert(not cn.parse(html .. ("a"):rep(2097152)))

-- Exercise the actual background script with a synthetic transport. Only
-- the canonical URL may be requested, even when the host has --no-ssl.
local curl = {INFO_RESPONSE_CODE = "status"}
for _, opt in ipairs({"USERAGENT", "SSL_VERIFYPEER", "SSL_VERIFYHOST", "FOLLOWLOCATION",
                      "CONNECTTIMEOUT", "TIMEOUT", "CAINFO", "PROXY", "IPRESOLVE"}) do
    curl["OPT_" .. opt] = opt
end
local status, body
function curl.easy()
    local h = {}
    function h:setopt_url(u) assert(u == named); return true end
    function h:setopt(k, v) self[k] = v; return true end
    function h:setopt_writefunction(fn) self.receive = fn; return true end
    function h:perform()
        assert(self.SSL_VERIFYPEER == 1 and self.SSL_VERIFYHOST == 2 and self.FOLLOWLOCATION == 0)
        assert(self.CONNECTTIMEOUT > 0 and self.TIMEOUT > 0)
        return self.receive(body:sub(1, 48)) and self.receive(body:sub(49))
    end
    function h:getinfo(k) assert(k == "status"); return status end
    function h:close() end
    return h
end
local result
function LaunchSubScript(script, _, _, ...)
    local worker = setfenv(assert(loadstring(script)), {
        require = function(mod) assert(mod == "lcurl.safe"); return curl end,
        assert = assert, table = table,
    })
    result = { worker(...) }
    return 5
end
local function response(http, content, expected)
    status, body, result, launch.subScripts[5] = http, content, nil, nil
    local called = 0
    cn.download(page .. "测试_01", function(ok, data, u)
        assert(ok == expected and u == named)
        if ok then assert(data == code) else assert(data:find("PoB Code", 1, true)) end
        called = called + 1
    end)
    assert(called == 0 and launch.subScripts[5].type == "DOWNLOAD")
    launch.subScripts[5].callback(unpack(result))
    assert(called == 1)
end
response(200, html, true)
response(302, html, false)
response(404, html, false)
response(200, "unavailable", false)
response(200, html .. ("X"):rep(2097152), false)
LaunchSubScript = function() return nil end
blocked(named)
LaunchSubScript = function() error("worker unavailable") end
blocked(named)
print("PoE2DB public imports and WeGame handoff passed")
