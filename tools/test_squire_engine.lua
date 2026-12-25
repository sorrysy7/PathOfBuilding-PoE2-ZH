-- Exercise the original 0.28 CALCULATOR path. This is a coverage test of
-- individual attack parts, not a claim about AI, proc frequency or uptime.
return function(load,output)
local Engine=LoadModule("Adapter/CalcFixes/SquireEngine")
local Skills=LoadModule("Adapter/CalcFixes/SquireSkills")
local function item(raw)
    if not raw:match("^Rarity:") then raw="Rarity: NORMAL\n"..raw.."\nImplicits: 0" end
    local obj=new("Item"):Item(raw)
    assert(obj.base,raw)
    obj:BuildModList()
    return obj
end
local function hands(main,off) return {["Weapon 1"]=main,["Weapon 2"]=off} end
local function gem(id,corrupt)
    local e=assert(data.skills[id],id)
    return Skills.entry({skillId=id,gemData=assert(data.gems[data.gemForSkill[e]]),
        level=math.min(20,#e.levels),corruptLevel=corrupt,corrupted=corrupt~=nil})
end
local function base(key,n) return modLib.createMod(key,"BASE",n,"Squire test") end
local cache=GlobalCache.cachedData.CALCULATOR
local group,mainEnv=build.mainSocketGroup,build.calcsTab.mainEnv
local primary=mainEnv.player.mainSkill
local function calculate(req)
    local r,err=Engine.run(req)
    assert(GlobalCache.cachedData.CALCULATOR==cache,"lost player's calculator cache")
    assert(build.mainSocketGroup==group and build.calcsTab.mainEnv==mainEnv
        and mainEnv.player.mainSkill==primary,"changed player state")
    assert(r,req.skill.id..": "..tostring(err))
    assert(r.skill.activeEffect.grantedEffect.id==req.skill.id)
    assert(r.skill.actor~=mainEnv.player and r.skill.actor.modDB~=mainEnv.modDB)
    return r
end

-- Same eligibility as the socketable gem picker. Include skills with a
-- Melee tag even if their first stat set doesn't carry a melee hit.
local maces,staff,dagger=item("Akoyan Club"),item("Aegis Quarterstaff"),item("Bloodletting Dagger")
local shield=item("Aureate Targe")
local talisman,crossbow=item("Alpha Talisman"),item("Alloy Crossbow")
local forbidden={hands(talisman),hands(crossbow),hands(maces,talisman),hands(maces,crossbow)}
-- A multi-weapon entry may still work on a legal main hand. Do not let
-- one usable type bypass the restriction on its other advertised types.
local mixed=copyTable(data.skills.SunderPlayer,true)
mixed.weaponTypes={["One Hand Mace"]=true,Talisman=true,Crossbow=true}
local selectable=Skills.entry({grantedEffect=mixed,level=20})
assert(Skills.fits(selectable,hands(maces)))
for _,items in ipairs(forbidden) do assert(not Skills.fits(selectable,items)) end
local options={}
for _,weapon in ipairs({maces,item("Aberrant Sledge"),dagger,item("Broadsword"),
            item("Ancestral Sword"),staff,item("Akoyan Spear")}) do
    options[#options+1]=hands(weapon)
    if data.weaponTypeInfo[weapon.type].oneHand then
        options[#options+1]=hands(weapon,shield)
        options[#options+1]=hands(weapon,item(weapon.baseName))
        options[#options+1]=hands(weapon,weapon==maces and dagger or maces)
    end
end
local defs={}
for _,g in pairs(data.gems) do
    local e=g.grantedEffect
    if e and not e.fromItem and not e.fromTree and not e.support and e.skillTypes
            and (e.skillTypes[SkillType.Melee] or g.tags and g.tags.melee) then
        defs[#defs+1]=g
    end
end
table.sort(defs,function(a,b) return a.id<b.id end)
local attacks,rejected,parts,empty,variants=0,0,0,0,0
local talismanOnly=0
local zeroFirst={ElementalSunderingPlayer=true,FrozenLocusPlayer=true,RollingSlamPlayer=true,
    SandblastPlayer=true,SpearfieldPlayer=true,TempestBellPlayer=true}
for _,g in ipairs(defs) do
    local e=g.grantedEffect
    local entry=Skills.entry({skillId=e.id,gemData=g,level=math.min(20,#e.levels)})
    -- A general weapon match for another slot/layout must never mask an
    -- invalid Squire weapon. Test both the picker and the calculation path.
    for _,items in ipairs(forbidden) do
        assert(not Skills.fits(entry,items),e.id..": accepted Talisman or crossbow")
        assert(not Engine.run({build=build,level=90,skill=entry,items=items}),
            e.id..": calculated a forbidden Squire weapon")
    end
    if e.weaponTypes and next(e.weaponTypes)=="Talisman" and not next(e.weaponTypes,"Talisman") then
        assert(entry.unsupported,e.id..": Talisman-only gem was selectable")
        talismanOnly=talismanOnly+1
    end
    local fit
    for _,items in ipairs(options) do
        if Skills.fits(entry,items) then fit=items break end
    end
    if entry.unsupported then
        assert(not fit and not Engine.run({build=build,level=90,skill=entry,items=hands(maces)}))
        rejected=rejected+1
    else
        assert(fit,e.id..": no compatible weapon in matrix")
        local damagingPart
        for index in ipairs(e.statSets) do
            local r=calculate({build=build,level=90,skill=entry,items=fit,part=index,
                mods={base("Str",150),base("Dex",150),base("Int",150)}})
            assert(r.skill.activeEffect.statSet.index==index,e.id)
            local y=r.output
            local dps=(y.TotalDPS or 0)+(y.TotalDotDPS or 0)
            assert(dps>=0 and dps<math.huge,e.id..": invalid DPS")
            if dps==0 then
                assert(index==1 and zeroFirst[e.id],e.id..": unexpected zero part "..index)
                empty=empty+1
            else
                damagingPart=damagingPart or index
            end
            parts=parts+1
        end
        assert(damagingPart,e.id..": no damaging part")
        -- Check the same stat set with each remaining valid weapon layout:
        -- one/two handed, same/different weapon types and shields.
        for _,items in ipairs(options) do
            if items~=fit and Skills.fits(entry,items) then
                local other=calculate({build=build,level=90,skill=entry,items=items,part=damagingPart,
                    mods={base("Str",150),base("Dex",150),base("Int",150)}}).output
                local dps=(other.TotalDPS or 0)+(other.TotalDotDPS or 0)
                assert(dps>0 and dps<math.huge,e.id..": invalid weapon combination")
                variants=variants+1
            end
        end
        attacks=attacks+1
    end
end
assert(attacks==69 and rejected==17 and talismanOnly==8 and parts==131 and empty==6,
    ("0.28 melee coverage changed: %d attacks %d rejected (%d Talisman) %d parts %d zero")
        :format(attacks,rejected,talismanOnly,parts,empty))

-- Real equipment parsing, independently rolled weapons, local attack speed,
-- strength scaling and spell-to-attack conversion, with no borrowed tree.
local function sprinkler(roll)
    return item(([[Rarity: UNIQUE
Brutus' Lead Sprinkler
Morning Star
Implicits: 0
%d%% increased Physical Damage
10%% increased Attack Speed
5 to 10 Added Attack Fire Damage per 25 Strength]]):format(roll))
end
local left,right=sprinkler(114),sprinkler(96)
local gear=hands(left,right)
local request={build=build,level=92,items=gear,skill=gem("SunderPlayer",1),
    mods={base("Str",1434)},part=1}
local originalList,originalSpeed=left.slotModList[1],left.weaponData[1].AttackRate
local y=calculate(request).output
assert(y.Str==1434 and y.Dex==0 and y.Int==0 and y.HitChance==100)
assert(y.MainHand.PhysicalHitAverage>y.OffHand.PhysicalHitAverage)
assert(y.AverageBurstHits==2 and math.abs(y.TotalDPS-y.AverageBurstDamage*y.Speed)<0.01)
assert(y.IgniteDPS>0 and y.TotalDotDPS>0 and y.CritChance>0)
local corruptLevel=request.skill.gem.corruptLevel
gear.Gloves=item([[Rarity: RARE
Test Hands
Ornate Mitts
Implicits: 0
+2 to Level of all Melee Skills]])
gear["Body Armour"]=item([[Rarity: UNIQUE
Irongrasp
Knight Armour
Implicits: 0
Iron Grip
Iron Will]])
local noCrown=calculate(request)
assert(noCrown.skill.activeEffect.level==23 and noCrown.output.GemLevel==23)
gear.Helmet=item([[Rarity: UNIQUE
Crown of Eyes
Vermeil Circlet
Implicits: 0
Increases and Reductions to Spell damage also apply to Attacks]])
local crown=calculate(request)
local sources=crown.skill.skillModList:Tabulate("INC",crown.skill.skillCfg,"Damage")
local inc=0
for _,v in ipairs(sources) do inc=inc+v.value end
assert(inc==717 and crown.output.TotalDPS>noCrown.output.TotalDPS)
request.enemyMods={base("FireResist",50)}
local resistant=calculate(request).output
assert(resistant.TotalDPS<crown.output.TotalDPS and resistant.IgniteDPS<crown.output.IgniteDPS)
request.enemyMods=nil
assert(calculate(request).output.TotalDPS==crown.output.TotalDPS)
assert(left.slotModList[1]==originalList and left.weaponData[1].AttackRate==originalSpeed)
assert(request.skill.gem.corruptLevel==corruptLevel and not request.skill.gem.statSet)

-- Poison unrelated owner fields. The attack must depend only on explicit
-- transfers, Squire gear, requested gems and encounter settings.
request.build={data=build.data,spec={tree=build.spec.tree,allocNodes={bad=true}},
    characterLevel=1,itemsTab={},skillsTab={},configTab={},partyTab={}}
assert(calculate(request).output.TotalDPS==crown.output.TotalDPS)
request.skill=gem("ShadowAssaultPlayer")
assert(not Engine.run(request),"dagger attack accepted dual maces")
request.items=hands(dagger)
assert(calculate(request).output.TotalDPS>0)
request.skill,request.items=gem("WhirlingAssaultPlayer"),hands(staff)
request.supports={gem("SupportRagePlayerThree"),gem("SupportAncestralCallPlayerTwo")}
request.mods={base("Multiplier:RageStack",10)}
local partial=calculate(request)
request.mods={base("Multiplier:RageStack",31)}
local full=calculate(request)
assert(#partial.supports==1 and partial.supports[1]=="SupportRagePlayerThree")
assert(partial.output.Rage==10 and full.output.Rage==30)
assert(partial.output.Speed>full.output.Speed and full.output.AverageDamage>partial.output.AverageDamage)
-- A failing nested calculation must restore the original entry and clear
-- the recursion guard before another calculation can succeed.
local nested,private
local fault=setmetatable({}, {__index=function()
    private=GlobalCache.cachedData.CALCULATOR
    local _,reason=Engine.run(request)
    nested=reason
    error("injected item lookup failure")
end})
local _,reason=Engine.run({build=build,items=fault,skill=request.skill})
assert(private~=cache and nested=="recursive calculation" and reason:find("injected item lookup failure"))
assert(GlobalCache.cachedData.CALCULATOR==cache)
assert(calculate(request).output.TotalDPS==full.output.TotalDPS)
output("SQUIRE_ENGINE",attacks,rejected,parts,empty,variants,talismanOnly,"dual","corruption","supports","rage","isolation")
end
