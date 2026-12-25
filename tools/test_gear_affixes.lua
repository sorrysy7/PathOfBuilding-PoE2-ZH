-- Exercise native crafting and the actual solver using an unowned test base.
-- The two candidate rings are disposable and never enter the live item pool.
return function(build,Affixes,Preview,expectedDamage)
    local scratch=Preview.build(build,{})
    local calc,before=scratch.calcsTab:GetMiscCalculator()
    local revision,slot=build.outputRevision,build.itemsTab.slots["Ring 1"].selItemId
    local function close(a,b)
        return a==b or a and b and math.abs(a-b)<1e-6*math.max(1,math.abs(b))
    end
    local function pct(base,after)
        if base and base>0 and base<math.huge and after and after<math.huge then
            return (after-base)*100/base
        end
    end
    local function measure(item)
        return calc({repSlotName="Ring 1",repItem=item},false)
    end
    local raw="Rarity: RARE\nPreview\nIron Ring\nItem Level: 40\nImplicits: 0\n+76 to maximum Life"
    local item=new("Item"):Item(raw)
    local entry={name="Ring 1",current=item}
    local steps=0
    local function yieldProgress(done,total)
        assert(done>=steps and done<=total)
        steps=done
    end
    local function verify(result,level)
        assert(result.item.base==item.base and result.item.rarity=="RARE")
        assert(result.itemLevel==level and result.item.itemLevel==level and result.skipped==0)
        local blank=new("Item"):Item(result.item.raw)
        for i=1,3 do blank.prefixes[i],blank.suffixes[i]={modId="None"},{modId="None"} end
        blank:Craft()
        local blankOutput=measure(blank)
        local seen,selected={},{}
        for _,side in ipairs({"prefixes","suffixes"}) do
            assert(#result[side]<=3)
            for i,c in ipairs(result[side]) do
                local mod=blank.affixes[c.id]
                assert(mod and mod.type==(side=="prefixes" and "Prefix" or "Suffix"))
                assert(not seen[mod.group] and mod.level<=level and mod.level==c.level)
                assert(result.item[side][i].modId==c.id and #c.text>0)
                seen[mod.group]=true
                selected[#selected+1]=mod
                local single=new("Item"):Item(blank.raw)
                single[side][1]={modId=c.id,range=0.5}
                single:Craft()
                local one=measure(single)
                assert(close(c.dps,pct(expectedDamage(blankOutput,before),expectedDamage(one,before))))
                assert(close(c.ehp,pct(blankOutput.TotalEHP,one.TotalEHP)))
                assert(c.reason or (c.dps or 0)~=0 or (c.ehp or 0)~=0)
            end
        end
        assert(#selected>0)
        for i,mod in ipairs(selected) do
            local tags={}
            for j,other in ipairs(selected) do
                if i~=j then for _,tag in ipairs(other.tags or {}) do tags[tag]=true end end
            end
            assert(blank:GetModSpawnWeight(mod,tags)>0)
        end
        local combined=measure(new("Item"):Item(result.item.raw))
        assert(close(result.dps,pct(expectedDamage(before,before),expectedDamage(combined,before))))
        assert(close(result.ehp,pct(before.TotalEHP,combined.TotalEHP)))
    end
    local r=assert(Affixes.suggest(scratch,entry,"damage",yieldProgress))
    assert(steps>0 and r.evaluations>0 and not r.assumedLevel)
    verify(r,40)
    verify(assert(Affixes.suggest(scratch,entry,"defence",nil,82)),82)
    assert(not Affixes.suggest(scratch,entry,"balanced",nil,-1))
    assert(not Affixes.suggest(scratch,{name="Ring 1"},"balanced"))
    assert(item.raw==raw and item.id==nil and build.outputRevision==revision)
    assert(build.itemsTab.slots["Ring 1"].selItemId==slot)
end
