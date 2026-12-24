-- Use the real Unique database, parser, crafting path and calculator.
-- Rolls are pinned to their maxima so the user's default quality is irrelevant.
return function(load,output,switch)
    local saved=assert(build:SaveDB("test"))
    load([=[<PathOfBuilding2>
    <Build targetVersion="0_1" className="Sorceress" level="95" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="ITEMS"/>
    <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
        <Gem nameSpec="Fireball" skillId="FireballPlayer" enabled="true" level="12" quality="10"/>
    </Skill></SkillSet></Skills>
    </PathOfBuilding2>]=])
    local A=LoadModule("Adapter/CalcFixes/CraftAugments")
    local stock=assert(main.uniqueDB.list["Morior Invictus, Grand Regalia"])
    local tab,slot=build.itemsTab,"Body Armour"
    local function measure(item,n)
        item.id=1
        tab:AddItem(item,true)
        tab:PopulateSlots()
        tab.slots[slot]:SetSelItemId(1)
        build.buildFlag=true
        runCallback("OnFrame")
        assert(not launch.promptMsg,launch.promptMsg)
        local env=build.calcsTab.mainEnv
        local db=env.modDB
        assert(db:GetMultiplier("RunesSocketedInBody Armour")==n)
        local stats={}
        for _,k in ipairs({"Spirit","Life","Mana","Str","Dex","Int","ElementalResist","ChaosResist","StunThreshold","LifeRegen"}) do
            stats[k]=db:Sum("BASE",nil,k)
        end
        for _,k in ipairs({"Armour","Evasion","EnergyShield"}) do stats[k]=db:Sum("INC",nil,k) end
        -- The critical damage modifier lives inside EnemyModifier, unlike the other nine.
        stats.CritMultiplier=env.enemyDB:Sum("INC",{flags=ModFlag.Hit},"CritMultiplier")
        return stats
    end
    local function check(group,expected)
        local item=assert(A.clone(stock))
        item.variantAlt,item.variantAlt2,item.variantAlt3=unpack(group)
        for _,line in ipairs(item.explicitModLines) do if line.range then line.range=1 end end
        item:BuildModList()
        local baseline=measure(item,0)
        local function verify(n)
            local actual=measure(item,n)
            for k,rate in pairs(expected) do
                local delta=actual[k]-baseline[k]
                assert(delta==rate*n,k.." at "..n.." filled sockets: "..delta.." vs "..rate*n)
            end
        end
        for i=1,5 do
            if i==5 then
                item=assert(A.corrupt(build,item))
                verify(4) -- an empty corruption socket must grant nothing
            end
            item=assert(A.change(build,item,i,"Iron Rune",slot))
            verify(i)
        end
        item=assert(A.change(build,item,2,"None",slot))
        verify(4) -- a hole in the middle must not truncate the count
    end
    check({3,6,9},{Spirit=14,Life=60,Mana=60})
    check({12,16,21},{Armour=12,Evasion=12,EnergyShield=12,ElementalResist=10,ChaosResist=13})
    check({19,25,27},{Str=7,Dex=7,Int=7,LifeRegen=12,CritMultiplier=-20})
    check({23,16,27},{StunThreshold=90,ElementalResist=10,CritMultiplier=-20})
    assert(stock.itemSocketCount==4 and not stock.corrupted)
    load(saved)
    output("REGALIA_VARIANTS","OK")
end
