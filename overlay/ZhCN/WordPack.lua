-- The input is data. No Lua evaluation, remote paths, format strings or patterns.
local channel=os.getenv("POB2_WORD_CHANNEL") or "0.28.0-zh.1"
assert(channel:match("^%d+%.%d+%.%d+%-zh%.%d+$"),"Invalid language channel")
local pack = { client = channel, maxSize = 262144 }
local function numbers(s)
    local out = {}
    for token in s:gmatch("[+-]?%d+%.?%d*%%?") do
        out[#out+1] = token:gsub("%.%%?$", "")
    end
    return table.concat(out, "|")
end

local function validText(s)
    return #s > 0 and #s <= 1024 and not s:find("[%c%^]") and not s:find("://",1,true)
        and not s:find("^ ") and not s:find(" $")
end

local function validPair(key, value, hasGlyph)
    if not validText(key) or not validText(value) or key:find("[^ -~]") or not key:find("[A-Za-z]") then return false end
    local han = false
    for char in value:gmatch("[\128-\255][\128-\191]*") do
        if not hasGlyph(char) then return false end
        if char >= "\228\184\128" and char < "\234\128\128" then han = true end
    end
    return han and numbers(key)==numbers(value)
end

function pack.parse(raw, hasGlyph)
    if type(raw) ~= "string" or #raw > pack.maxSize or raw:sub(-1) ~= "\n" then return end
    local first = raw:find("\n",1,true)
    if not first or first > 110 then return end
    local target, rev, expected = raw:sub(1,first-1):match("^POB2%-ZH/1\t([^\t]+)\t([1-9]%d*)\t([a-f0-9]+)$")
    if target~=pack.client or #rev>9 or #expected~=64 then return end
    local body = raw:sub(first+1)
    local ok, sha = pcall(require,"sha2")
    if not ok or sha.sha256(body)~=expected then return end
    local words, count = {}, 0
    for line in body:gmatch("([^\n]*)\n") do
        count=count+1
        if count>2048 or #line>2049 then return end
        local key,value = line:match("^([^\t]+)\t([^\t]+)$")
        if not key or words[key] or not validPair(key,value,hasGlyph) then return end
        words[key]=value
    end
    return { rev=tonumber(rev), words=words, count=count, digest=expected }
end

function pack.read(path)
    local f=io.open(path,"rb")
    if not f then return end
    local bytes=f:read(pack.maxSize+1)
    f:close()
    return bytes
end

-- Only overwrite an inactive slot. Even a failed write on Windows (which
-- cannot rename over an existing file) leaves the last complete slot intact.
local function write(path, bytes)
    local f=io.open(path,"wb")
    if not f then return false end
    local wrote=f:write(bytes)
    local closed=f:close()
    return wrote and closed and pack.read(path)==bytes
end

function pack.open(path,hasGlyph)
    local self={ mode="manual", latest={rev=0, words={}, count=0} }
    local base=path and (path.."PoB2-words-"..pack.client.."-")
    if base then
        local mode=pack.read(base.."mode.txt")
        if mode=="auto" or mode=="builtin" then self.mode=mode end
        for _,slot in ipairs({"a","b"}) do
            local data=pack.parse(pack.read(base..slot..".txt"),hasGlyph)
            if data and data.rev>self.latest.rev then self.latest,self.slot=data,slot end
        end
    end
    function self:setMode(mode)
        if mode==self.mode then return true end
        if not base or not write(base.."mode.txt",mode) then return false end
        self.mode=mode
        return true
    end
    function self:accept(raw)
        local data=pack.parse(raw,hasGlyph)
        if not data then return false,"invalid" end
        if data.rev<self.latest.rev then return false,"old" end
        if data.rev==self.latest.rev then
            if data.digest~=self.latest.digest then return false,"conflict" end
            if self.mode~="builtin" then return false,"same" end
        else
            local slot=self.slot=="a" and "b" or "a"
            if not base or not write(base..slot..".txt",raw) then return false,"disk" end
            self.latest,self.slot=data,slot
        end
        if self.mode=="builtin" and not self:setMode("manual") then return false,"disk" end
        return true,"applied"
    end
    return self
end
return pack
