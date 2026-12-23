-- Public read-only endpoint. Do not inherit the generic downloader's
-- optional --no-ssl behavior, shared headers, redirect or POST settings.
local request = {}
local upstream = "https://raw.githubusercontent.com/sorrysy7/PathOfBuilding-PoE2-ZH/refs/heads/zh-updates/"
local mirror = "https://gitee.com/api/v5/repos/seanqinrhonin/PathOfBuilding-PoE2-ZH/contents/"
local api = "https://api.github.com/repos/sorrysy7/PathOfBuilding-PoE2-ZH/contents/"
local script = [[
    local url,limit,ca,proxy=...
    local curl=require("lcurl.safe")
    local easy=assert(curl.easy())
    assert(easy:setopt_url(url))
    if url:find("https://api.github.com/repos/sorrysy7/PathOfBuilding-PoE2-ZH/contents/",1,true)==1 then
        assert(easy:setopt(curl.OPT_HTTPHEADER,{"Accept: application/vnd.github.raw+json"}))
    end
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
    local active=true
    launch.subScripts[id]={type="DOWNLOAD",callback=function(...)
        if not active then return end
        active=false
        return callback(...)
    end}
end

-- Read only the inline contents. Never follow a response-provided download URL.
-- The standard Lua base64 module silently strips non-alphabet bytes, so require
-- the exact canonical encoding, including padding and padding bits.
local function decodeMirror(body,name,max)
    local obj,pos,err=require("dkjson").decode(body)
    if err or type(obj)~="table" or body:sub(pos):find("%S")
        or obj.type~="file" or obj.name~=name or obj.path~=name or obj.encoding~="base64"
        or type(obj.size)~="number" or obj.size<1 or obj.size>max or obj.size%1~=0
        or type(obj.content)~="string" or #obj.content~=4*math.ceil(obj.size/3)
        or obj.content:find("[^a-zA-Z0-9+/=]") then return end
    local codec=require("base64")
    local raw=codec.decode(obj.content)
    if #raw==obj.size and codec.encode(raw)==obj.content then return raw end
end

function request.mirror(pack,callback)
    local name=pack.client..".txt"
    local limit=4*math.ceil(pack.maxSize/3)+4096
    fetch(mirror..name.."?ref=zh-updates",limit,function(body,err)
        if err then return callback(nil,err) end
        if type(body)~="string" or #body>limit then return callback(nil,"invalid") end
        local ok,raw=pcall(decodeMirror,body,name,pack.maxSize)
        if not ok or not raw then return callback(nil,"invalid") end
        callback(raw)
    end)
end

function request.start(pack,callback)
    local name=pack.client..".txt"
    fetch(upstream..name,pack.maxSize,function(body,err)
        -- The word channel is data-only and is not signed like the plugin
        -- bundle. Keep both fallback requests on the publisher's repository.
        if err and err~="missing" and err~="invalid" then
            return fetch(api..name.."?ref=zh-updates",pack.maxSize,callback)
        end
        return callback(body,err)
    end)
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
