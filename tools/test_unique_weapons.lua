-- Exercise the stock Items browser on disposable builds. A usable item may
-- still disable the selected skill, even when its defence score is excellent.
return function(load)
    local function trial(skill, base, swap)
        local hand=swap and "Weapon 1 Swap" or "Weapon 1"
        load(([=[<PathOfBuilding2>
  <Build targetVersion="0_1" className="Warrior" level="90" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
  <Skills activeSkillSet="1"><SkillSet id="1"><Skill %s enabled="true" mainActiveSkill="1"><Gem nameSpec="%s" skillId="%sPlayer" enabled="true" level="12" quality="10"/></Skill></SkillSet></Skills>
  <Items activeItemSet="1"><Item id="1">
Rarity: NORMAL
%s
Item Level: 80
Implicits: 0
</Item><Item id="2">
Rarity: NORMAL
Greatsword
Item Level: 80
Implicits: 0
</Item><ItemSet id="1">%s<Slot name="%s" itemId="1"/></ItemSet></Items>
</PathOfBuilding2>]=]):format(swap and 'set1="false" set2="true"' or "",skill,skill:gsub(" ",""),base,
            swap and '<Slot name="Weapon 1" itemId="2"/>' or "",hand))
        while main.uniqueDB.loading do runCallback("OnFrame") end
        local db=build.itemsTab.controls.uniqueDB
        local original=build.calcsTab.mainEnv.player.mainSkill
        assert(original.activeEffect.grantedEffect.name==skill and not original.disableReason)
        local function search(mode)
            db:SetSortMode(mode)
            if mode~="NAME" then assert(db.sortDetail.stat,"Invalid stat sort") end
            local thread=coroutine.create(db.ListBuilder)
            repeat
                local ok,err=coroutine.resume(thread,db)
                assert(ok,err)
            until coroutine.status(thread)=="dead"
            return #db.list
        end
        db.controls.slot.selIndex=2
        if skill=="Whirling Assault" then
            -- The 0.28 engine splits melee quarterstaves from spell staves.
            for _,entry in ipairs({{"Screamcatcher","Staff",0},{"The Blood Thorn","Quarterstaff",1}}) do
                db.controls.search:SetText(entry[1],true)
                assert(search("NAME")==1 and db.list[1].type==entry[2],entry[1])
                for _,mode in ipairs({"CombinedDPS","FullDPS","TotalEHP"}) do
                    assert(search(mode)==entry[3],entry[1].." / "..mode)
                end
            end
            return
        end
        db.controls.search:SetText("Twisted Empyrean",true)
        assert(search("NAME")==1)
        local mace=db.list[1]
        assert(mace.type=="Two Hand Mace")
        assert(db:GetRowValue(1,1,mace):find(ZhCN.translate(mace.type),1,true))
        -- Satisfy every stat requirement so that only weapon usability matters.
        local stats=build.calcsTab.mainOutput
        local str,dex,int=stats.Str,stats.Dex,stats.Int
        stats.Str,stats.Dex,stats.Int=1000,1000,1000
        db.controls.requirement.selIndex=4
        assert(search("NAME")== (skill=="Eviscerate" and 0 or 1))
        db.controls.requirement.selIndex=1
        stats.Str,stats.Dex,stats.Int=str,dex,int
        for _,mode in ipairs({"CombinedDPS","FullDPS","TotalEHP"}) do
            local count=search(mode)
            assert(count==(skill=="Eviscerate" and 0 or 1),skill.." weapon filter failed for "..mode)
        end
        -- No search or sort state may keep hiding an item after switching back.
        assert(search("NAME")==1 and db.list[1]==mace)
        assert(build.calcsTab.mainEnv.player.mainSkill==original and not original.disableReason)
        local slots=build.itemsTab.slots
        assert(slots[hand].selItemId==1)
        if swap then
            assert(build.calcsTab.mainEnv.weaponSet==2 and build.itemsTab.activeItemSet.weaponSet==1)
            db.controls.slot.selIndex=3
            db.controls.search:SetText("",true)
            assert(search("TotalEHP")>0)
            for _,item in ipairs(db.list) do
                assert(build.itemsTab:IsItemValidForSlot(item,"Weapon 2 Swap"))
            end
            -- First test a forced off hand. Then test Ctrl+Shift with
            -- either hand valid on set 2 but only the main hand on set 1.
            local either=skill=="Fireball"
            if either then db.controls.slot.selIndex=1 end
            db.controls.search:SetText("Sacred Flame",true)
            assert(search("TotalEHP")==1 and db.list[1].type=="Sceptre")
            assert((db.zhHands[db.list[1]]["Weapon 1"] or false)==either)
            local old=IsKeyDown
            IsKeyDown=function(k) return k=="CTRL" or (either and k=="SHIFT") end
            db:OnSelClick(1,db.list[1],false)
            IsKeyDown=old
            assert(slots[hand].selItemId==1 and slots["Weapon 1"].selItemId==2)
            assert((slots["Weapon 2"].selItemId or 0)==0)
            assert(build.itemsTab.items[slots["Weapon 2 Swap"].selItemId].type=="Sceptre")
        end
    end
    trial("Eviscerate","Greatsword")
    trial("Eviscerate","Shortsword",true)
    trial("Boneshatter","Oak Greathammer")
    trial("Whirling Assault","Wrapped Quarterstaff")
    trial("Fireball","Oak Greathammer")
    trial("Fireball","Shortsword",true)
end
