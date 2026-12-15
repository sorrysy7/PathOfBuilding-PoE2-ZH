-- Public read-only endpoint. Do not inherit the generic downloader's
-- optional --no-ssl behavior, shared headers, redirect or POST settings.
local request = {}
local url = "https://raw.githubusercontent.com/sorrysy7/PathOfBuilding-PoE2-ZH/refs/heads/zh-updates/"
local script = [[
    local url,limit,ca,proxy=...
    local curl=require("lcurl.safe")
    local easy=assert(curl.easy())
    assert(easy:setopt_url(url))
    assert(easy:setopt(curl.OPT_USERAGENT,"PoB2-ZH/Words-1"))
    assert(easy:setopt(curl.OPT_SSL_VERIFYPEER,1))
    assert(easy:setopt(curl.OPT_SSL_VERIFYHOST,2))
    assert(easy:setopt(curl.OPT_FOLLOWLOCATION,0))
    assert(easy:setopt(curl.OPT_CONNECTTIMEOUT,5))
    assert(easy:setopt(curl.OPT_TIMEOUT,15))
    if ca then assert(easy:setopt(curl.OPT_CAINFO,ca)) end
    if proxy then assert(easy:setopt(curl.OPT_PROXY,proxy)) end
    local chunks,n={},0
    assert(easy:setopt_writefunction(function(s)
        n=n+#s
        if n>limit then return false end
        chunks[#chunks+1]=s
        return true
    end))
    local result=easy:perform()
    local code=easy:getinfo(curl.INFO_RESPONSE_CODE)
    easy:close()
    if n>limit then return "","invalid" end
    if not result then return "","network" end
    if code==404 then return "","missing" end
    if code~=200 then return "","network" end
    return table.concat(chunks)
]]
local function fetch(endpoint,limit,callback)
    local ca=os.getenv("POB_MAC_USER_DIR") and os.getenv("SSL_CERT_FILE") or nil
    local ok,id=pcall(LaunchSubScript,script,"","",endpoint,limit,ca,launch.proxyURL)
    if not ok or not id then return callback(nil,"network") end
    launch.subScripts[id]={type="DOWNLOAD",callback=callback}
end
function request.start(pack,callback)
    fetch(url..pack.client..".txt",pack.maxSize,callback)
end

function request.latest(callback)
    fetch("https://api.github.com/repos/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/latest",262144,function(body,err)
        if err or type(body)~="string" then return callback(nil,"network") end
        local ok,info=pcall(require("dkjson").decode,body)
        if ok and type(info)=="table" and not info.draft and not info.prerelease and type(info.tag_name)=="string" then
            local version=info.tag_name:match("^v?(%d+%.%d+%.%d+)$")
            if version and #version<=20 then return callback(version) end
        end
        callback(nil,"network")
    end)
end
return request
