-- Run via check_parity.lua. Both download callbacks and cache slots are
-- simulated. All data goes through the actual JSON, Base64 and word parser.
return function(output)
    local update=LoadModule("ZhCN/WordUpdate")
    local pack=LoadModule("ZhCN/WordPack")
    local request=LoadModule("ZhCN/WordRequest")
    local sha,codec,json=require("sha2"),require("base64"),require("dkjson")
    local name=pack.client..".txt"
    local mirror="https://gitee.com/api/v5/repos/seanqinrhonin/PathOfBuilding-PoE2-ZH/contents/"..name.."?ref=zh-updates"
    local upstream="https://raw.githubusercontent.com/sorrysy7/PathOfBuilding-PoE2-ZH/refs/heads/zh-updates/"..name
    local api="https://api.github.com/repos/sorrysy7/PathOfBuilding-PoE2-ZH/contents/"..name.."?ref=zh-updates"
    local origOpen,origLaunch,origSub=io.open,launch,LaunchSubScript
    local function exercise()
        local files,jobs={},{}
        local readOnly=false
        local prefix="fake/PoB2-words-"..pack.client.."-"
        io.open=function(path,mode)
            if path=="ZhCN/WordSample.txt" then return nil end
            assert(path:sub(1,#prefix)==prefix,path)
            if mode=="rb" then
                if not files[path] then return end
                return {read=function(_,max) return files[path]:sub(1,max) end,close=function() end}
            end
            assert(mode=="wb")
            if not readOnly then
                return {write=function(_,bytes) files[path]=bytes return true end,close=function() return true end}
            end
        end
        launch={versionNumber=pack.client:match("^(%d+%.%d+%.%d+)"),subScripts={}}
        function LaunchSubScript(script,_,__,url,limit)
            assert(script:find("OPT_SSL_VERIFYPEER,1",1,true) and script:find("OPT_SSL_VERIFYHOST,2",1,true))
            assert(script:find("OPT_FOLLOWLOCATION,0",1,true) and script:find("OPT_TIMEOUT,15",1,true))
            assert(script:find("OPT_CONNECTTIMEOUT,5",1,true))
            if url==api then
                assert(script:find("application/vnd.github.raw+json",1,true) and limit==pack.maxSize)
            end
            jobs[#jobs+1]={url=url,limit=limit}
            return #jobs
        end
        local function reply(expected,bytes,err)
            local id=#jobs
            assert(jobs[id] and jobs[id].url==expected)
            local cb=assert(launch.subScripts[id]).callback
            launch.subScripts[id]=nil
            cb(bytes,err)
            return cb
        end
        local function make(rev,body)
            body=body or "Options\t设置\n"
            return "POB2-ZH/1\t"..pack.client.."\t"..rev.."\t"..sha.sha256(body).."\n"..body
        end
        local function envelope(raw,replace)
            local obj={type="file",path=name,name=name,size=#raw,encoding="base64",content=codec.encode(raw),
                download_url="https://unused.invalid/ignore"}
            for k,v in pairs(replace or {}) do obj[k]=v end
            return json.encode(obj)
        end
        local applied=0
        local state=update.new("fake/",function(ch)return ch~="坏" end,function() applied=applied+1 end)
        local function begin()
            local n=#jobs
            state:check(false)
            state:check(false)
            assert(state.busy and state.status=="waiting" and #jobs==n+1)
            assert(jobs[#jobs].limit==4*math.ceil(pack.maxSize/3)+4096)
        end
        local function fallback(data,err)
            local n=#jobs
            reply(mirror,data,err)
            assert(state.busy and state.status=="checkingSource" and #jobs==n+1)
            assert(jobs[#jobs].url==upstream and jobs[#jobs].limit==pack.maxSize)
        end
        local function done(status,rev,count)
            assert(not state.busy and state.status==status,tostring(state.status).." expected "..status)
            assert(state.store.latest.rev==rev and applied==count and not next(launch.subScripts))
        end
        state:check(true)
        assert(#jobs==0)
        begin()
        local duplicate=reply(mirror,envelope(make(2)))
        done("applied",2,1)
        local n=#jobs
        duplicate(nil,"network")
        assert(#jobs==n)
        begin()
        fallback(envelope(make(2)))
        reply(upstream,make(3))
        done("applied",3,2)
        begin()
        fallback(envelope(make(3)))
        reply(upstream,nil,"timeout")
        reply(api,nil,"timeout")
        done("mirrorSame",3,2)
        begin()
        fallback(envelope(make(2)))
        reply(upstream,make(1))
        done("old",3,2)
        begin()
        reply(mirror,envelope(make(3,"Options\t偏好\n")))
        done("conflict",3,2)
        begin()
        fallback(nil,"missing")
        reply(upstream,make(3,"Options\t偏好\n"))
        done("conflict",3,2)
        for _,bad in ipairs({
            "{}", "{bad", envelope(make(4)).."junk", envelope(make(4),{type="dir"}),
            envelope(make(4),{name="bad"}),envelope(make(4),{path="bad"}),
            envelope(make(4),{size=0}),envelope(make(4),{size=pack.maxSize+1}),
            envelope(make(4),{size=#make(4)-1}),envelope(make(4),{encoding="raw"}),
            envelope(make(4),{content="*"..codec.encode(make(4)):sub(2)}),
            envelope((make(4):gsub("设置","偏好"))),envelope(make(4,"Options\t坏\n")),
            envelope(make(4,"Key 5\t数值 7\n")),string.rep("A",4*math.ceil(pack.maxSize/3)+4097)
        }) do
            begin()
            fallback(bad)
            reply(upstream,nil,"network")
            reply(api,nil,"network")
            done("invalid",3,2)
        end
        begin()
        fallback(nil,"connection timeout")
        reply(upstream,nil,"network")
        reply(api,nil,"network")
        done("network",3,2)
        begin()
        fallback(nil,"missing")
        reply(upstream,nil,"missing")
        done("missing",3,2)
        begin()
        fallback(nil,"missing")
        reply(upstream,string.rep("x",pack.maxSize+1))
        done("invalid",3,2)
        begin()
        fallback(envelope(make(1)))
        reply(upstream,make(4))
        done("applied",4,3)
        readOnly=true
        begin()
        reply(mirror,envelope(make(5)))
        done("disk",4,3)
        readOnly=false
        assert(state.store:setMode("builtin"))
        begin()
        fallback(envelope(make(4)))
        reply(upstream,nil,"network")
        reply(api,nil,"network")
        done("applied",4,4)
        assert(state.store.mode=="manual")
        begin()
        fallback(nil,"network")
        reply(upstream,make(4))
        done("same",4,4)
        begin()
        fallback(envelope("bad"))
        reply(upstream,make(5))
        done("applied",5,5)
        assert(pack.open("fake/",function()return true end).latest.rev==5)
        begin()
        fallback(nil,"network")
        reply(upstream,nil,"network")
        reply(api,make(6))
        done("applied",6,6)
        begin()
        fallback(nil,"network")
        reply(upstream,nil,"network")
        reply(api,make(6,"Options\t偏好\n"))
        done("conflict",6,6)
        begin()
        fallback(nil,"network")
        reply(upstream,nil,"network")
        reply(api,"<html>unavailable</html>")
        done("invalid",6,6)
        local seen
        request.latest(function(tag,err) assert(not err) seen=tag end)
        reply("https://api.github.com/repos/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/latest",
            '{"tag_name":"v0.27.0","draft":false,"prerelease":false}')
        assert(seen=="0.27.0")
        LaunchSubScript=function()return nil end
        state:check(false)
        done("network",6,6)
        LaunchSubScript=origSub
        return #jobs
    end
    local ok,n=pcall(exercise)
    io.open,launch,LaunchSubScript=origOpen,origLaunch,origSub
    assert(ok,n)
    output("MIRROR_WORDS",n,"Gitee contents, fallback, stale mirror, offline, conflicts, cache, disk")
end
