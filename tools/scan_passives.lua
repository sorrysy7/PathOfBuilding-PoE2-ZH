-- Run on the actual tree after ProcessStats, in two separate processes.
-- Count option stats once rather than re-counting the search-only copy
-- on a multiple-choice node. Report timeless jewel replacement nodes separately.
return function(tree,emit)
    local nodes,variants,stats,legion=0,0,0,0
    local lines,patched,signatures={}, {}, {}
    local function clean(s) return (tostring(s or ""):gsub("[\t\r\n]"," ")) end
    local function scan(prefix,id,choice,node,limit)
        for i=1,limit or #(node.sd or {}) do
            local text=node.sd[i]
            local parsed=node.mods[i] or {}
            local kind=parsed.combined and "combined" or not parsed.list and "unknown"
                or parsed.extra and "partial" or parsed.list[1] and "parsed" or "empty"
            local mods,extra={},false
            for _,m in ipairs(parsed.list or {}) do
                if m[1] and m[1].var=="ZhConditionalGains" then extra=true end
                mods[#mods+1]=modLib.formatMod(m)
            end
            local key=table.concat({prefix,id,choice,i},":")
            local detail=clean(table.concat(mods," | "))
            if extra then
                assert(kind=="parsed" and #mods==#modLib.zhPassives.lines[text],key)
                patched[text]=true
            end
            if prefix=="tree" then stats=stats+1 else legion=legion+1 end
            if emit then emit(key,id,choice,clean(node.dn),kind,clean(text),detail,extra) end
            lines[key]={kind=kind,extra=extra,text=text}
            signatures[#signatures+1]=table.concat({key,kind,clean(text),detail},"\t")
        end
    end
    for id,node in pairs(tree.nodes) do
        nodes=nodes+1
        scan("tree",id,"-",node,node.isMultipleChoiceVariant and #node.stats or nil)
        for choice,sub in pairs(node.options or {}) do
            variants=variants+1
            scan("tree",id,choice,sub)
        end
    end
    for id,node in pairs(tree.legion.nodes) do scan("legion",id,"-",node) end
    table.sort(signatures)
    local function compare(previous)
        local changes,total=0,0
        for row in previous:gmatch("[^\n]+") do
            local key,kind=row:match("^([^\t]+)\t([^\t]+)")
            local current=assert(lines[key],"Missing tree row "..key)
            total=total+1
            if current.extra then
                assert(kind=="partial" or kind=="unknown","Native modifier overridden: "..key)
                changes=changes+1
            else
                assert(row==signatures[total],"Changed native modifier: "..key)
            end
        end
        assert(total==#signatures)
        for line in pairs(modLib.zhPassives.lines) do assert(patched[line],"Missing passive: "..line) end
        return changes
    end
    return {nodes=nodes,variants=variants,stats=stats,legion=legion,compare=compare,
        reference=table.concat(signatures,"\n").."\n"}
end
