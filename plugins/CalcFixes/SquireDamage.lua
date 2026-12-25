-- Expected direct hits of ONE Squire. This module never adds to the player's
-- output, the companion's native DPS or a Full DPS group.
local M = {}
local min,max,floor,ceil = math.min,math.max,math.floor,math.ceil

-- The public character's owner-side snapshot. Exclude Heart of Sacrifice
-- here: its two staircase bonuses are computed from the editable life pool.
function M.example()
    return {
        life=6917, str=514, squireLv=20, gemStr=0, inc=115, speed=36, critInc=98,
        heartDmg=7, heartCrit=2, gainCold=18, gainChaos=28,
        nearInc=146, nearSpeed=15, nearCrit=49, nearFire=27, nearLight=35, nearGain=20,
        critBase=0, critBonus=0, critBonusBase=0, nearCritBase=0, nearCritBonus=0, nearCritBonusBase=0,
        neverCrit=false, noCritBonus=false, physInc=0, eleInc=0, chaosInc=0,
        nearPhysInc=0, nearEleInc=0, nearChaosInc=0, nearPhys=0, nearCold=0, nearChaos=0,
        flatPhys=0, flatFire=0, flatCold=0, flatLight=0, flatChaos=0,
        gainPhys=0, gainFire=0, gainLight=0, nearGainPhys=0, nearGainFire=0, nearGainCold=0,
        nearGainLight=0, nearGainChaos=0, physGainFire=0, physGainCold=0, physGainLight=0, elemGainChaos=0,
        linkFire=62.5, linkPct=2, bannerPct=30,
        whirlLv=21, bellLv=21, quality=20, feeding=true, giant=true, siege=true,
        near=true, link=true, isolated=false, banner=false, intimidate=false, onslaught=false,
        weakness=0, haste=0, shock=0, res=0, chaosRes=0, reduction=0,
        levels=false, bell=true, hits=6, spins=1, waves=3, uptime=100, ailments=0,
        dex=0, int=0, gemDex=0, gemInt=0, rageSupport=false,
        rage=0, syncCombat=false, enemyNear=true,
    }
end

function M.owner(o)
    local x=M.example()
    for k,v in pairs(x) do
        if type(v)==type(o[k]) then x[k]=o[k]
        elseif k~="squireLv" and k~="whirlLv" and k~="bellLv" and k~="hits" and k~="spins"
            and k~="waves" and k~="uptime" and k~="bell" and k~="enemyNear" then
            if type(v)=="boolean" then x[k]=false else x[k]=0 end
        end
    end
    return x
end

local function stat(set,key)
    for _,row in ipairs(set.constantStats) do if row[1]==key then return row[2] end end
end

local function ratio(x) return max(0,1+x/100) end

-- Match CalcPerform.calculateAttributes: round the final attributes first,
-- then count full brackets for each modifier independently. The equipment
-- view is reusable across different Knight, gem and combat previews.
local function attributes(x,g,base)
    local function total(key,gem)
        local flat=base+(x[key] or 0)+(x[gem] or 0)+(g[key] or 0)
        return max(0,floor(flat*max(0,100+(g[key.."Inc"] or 0))/100+0.5))
    end
    local attrs={str=total("str","gemStr"),dex=total("dex","gemDex"),int=total("int","gemInt")}
    local scaled={}
    for _,mod in ipairs(g.perStat or {}) do
        local steps=floor(attrs[mod.stat]/mod.div)
        scaled[mod.key]=(scaled[mod.key] or 0)+steps*mod.value
    end
    return attrs,scaled
end

function M.rageAvailable(x,g)
    return (g.rageOnHit or 0)>0 or x.rageSupport==true
end

-- The engine now distinguishes spell staves from melee quarterstaves.
-- Follow the two native skills instead of treating all staves as melee.
function M.weaponFits(kind,skills)
    skills=skills or data.skills
    local wh,be=skills.WhirlingAssaultPlayer,skills.TempestBellPlayer
    return wh and wh.weaponTypes and wh.weaponTypes[kind]
        and be and be.weaponTypes and be.weaponTypes[kind]
end

function M.calc(x,g,skills)
    skills=skills or data.skills
    local wh,be,sq=skills.WhirlingAssaultPlayer,skills.TempestBellPlayer,skills.SquireCompanionPlayer
    if not wh or not be or not sq or not be.statSets[3] then return nil,"data" end
    if not g or not M.weaponFits(g.weaponType,skills) or not g.aps or g.aps<=0 then return nil,"staff" end
    local function gear(k) return g[k] or 0 end
    local function near(k) return x.near and x[k] or 0 end
    if x.whirlLv<1 or x.bellLv<1 then return nil,"data" end
    local wl=min(#wh.levels,x.whirlLv+(x.levels and gear("melee")+gear("strike") or 0))
    local bl=min(#be.levels,x.bellLv+(x.levels and gear("melee")+gear("bellLevel") or 0))
    local w,b,s=wh.levels[wl],be.levels[bl],sq.statSets[1].levels[x.squireLv]
    if not w or not b or not s then return nil,"data" end
    local bell,impact,wave=unpack(be.statSets)
    local combo=stat(bell,"active_skill_required_number_of_combo_stacks")
    if x.hits<1 or x.spins<1 then return nil,"hits" end
    local attrs,scaled=attributes(x,g,s[1])
    local str=attrs.str
    local iron=g.crown and g.iron and floor(str/2) or 0
    local steps=floor(x.life/100)
    local inc=x.inc+steps*x.heartDmg+near("nearInc")+gear("inc")+iron+(g.crown and gear("spell") or 0)+(scaled.inc or 0)
    local banner=x.banner and x.bannerPct or 0
    -- One stack setting for the Squire, even with two sources of Rage.
    -- Rage III grants attack speed only while below the maximum.
    local canGainRage=M.rageAvailable(x,g)
    local maxRage=max(0,min(30,30+gear("maxRageBonus")))
    local rage=canGainRage and min(maxRage,max(0,floor(tonumber(x.rage) or 0))) or 0
    local support=x.rageSupport and skills.SupportRagePlayerThree
    local rageSpeed=support and rage<maxRage and stat(support.statSets[1],"support_rage_attack_speed_+%_while_not_at_maximum_rage") or 0
    local speed=x.speed+near("nearSpeed")+gear("speed")+banner+(x.onslaught and 20 or 0)+x.haste+(scaled.speed or 0)+rageSpeed
    if speed<=-100 then return nil,"speed" end
    local turn=(1/g.aps+w.additionalAttackTime)/ratio(speed)
    local drop=x.bell and 1/(g.aps*ratio(b.attackSpeedMultiplier)*ratio(speed)) or 0
    -- Model Finality starting when the previous bell spends its Combo. The
    -- placement animation overlaps the lock. Hits are spread uniformly over
    -- each full turn, and deal damage even while they cannot earn new Combo.
    -- Neither of these skills advertises a Final Strike for the crit bonus.
    local finality=x.bell and combo*gear("finalityPerCombo") or 0
    local locked=max(0,finality-drop)
    local spins=x.bell and max(x.spins,ceil(locked/turn+combo/x.hits-1e-9)) or 1
    local period=max(x.bell and b.cooldown or 0,turn*spins+drop)
    -- Clock starts just after placing the previous bell. Only successful
    -- enemy Strikes pay for the next one. Do not count a hit on the bell
    -- as a combo point. One bell at a time, no overlapping copies.
    local interval=stat(wave,"bell_shockwave_cooldown_ms")/1000
    local window=min(stat(bell,"base_skill_effect_duration")/1000,turn*spins)
    local cap=x.bell and min(stat(bell,"bell_hit_limit"),ceil(window/interval),x.hits*spins) or 0
    local waves=min(cap,x.waves)
    local critInc=x.critInc+steps*x.heartCrit+near("nearCrit")+gear("critInc")
    local critBase=gear("crit")+gear("critBase")+(x.critBase or 0)+near("nearCritBase")
    local chance=x.neverCrit and 0 or min(100,max(0,critBase*ratio(critInc)+x.weakness))
    local baseBonus=(x.critBonusBase or 0)+near("nearCritBonusBase")
    local incBonus=(x.critBonus or 0)+near("nearCritBonus")
    -- Gear.critBonus already includes the product of its own flat and
    -- increased bonuses. Apply only the missing terms from the summon.
    local bonus=x.noCritBonus and 0 or g.maligaro and 250 or (100+gear("critBonus")
        +baseBonus*ratio(gear("critBonusInc"))+(100+gear("critBonusBase")+baseBonus)*incBonus/100)
    local critAvg=1+chance*bonus/10000
    local used=1+(x.bell and period<=8 and 1 or 0)
    local perSkill=stat(sq.statSets[1],"dynamic_minion_skills_used_in_8_seconds_damage_+%_final")
    local more=ratio(used*perSkill)*(x.giant and 1.2 or 1)*(x.feeding and 1.35 or 1)
        *(x.siege and x.isolated and 1.25 or 1)*ratio(banner)*ratio(rage)
    local taken=ratio(x.shock+(x.intimidate and 10 or 0))
    local link=x.link and x.linkFire+x.linkPct*x.life/100 or 0
    local function flatDamage(key,kind)
        return gear(key)+(scaled[key] or 0)+(x["flat"..kind] or 0)+near("near"..kind)
    end
    local flat={phys=flatDamage("phys","Phys"),fire=flatDamage("fire","Fire")+link,
        cold=flatDamage("cold","Cold"),light=flatDamage("light","Light"),chaos=flatDamage("chaos","Chaos")}
    local base=flat.phys+flat.fire+flat.cold+flat.light+flat.chaos
    -- Gains use the same unscaled base, never other gains. The random element
    -- contributes ONCE. Grouping elemental resistances assumes equal resists.
    local runeGain=gear("runeGain")*gear("runes")
    local random=(gear("gain")+near("nearGain")+runeGain)/3
    local function extra(key)
        return gear("gain"..key)+(x["gain"..key] or 0)+near("nearGain"..key)
    end
    local gain={phys=extra("Phys"),fire=extra("Fire")+random,cold=extra("Cold")+random,
        light=extra("Light")+random,chaos=extra("Chaos")}
    local fromPhys={fire=x.physGainFire or 0,cold=x.physGainCold or 0,light=x.physGainLight or 0}
    local typed={phys=(x.physInc or 0)+near("nearPhysInc"),chaos=(x.chaosInc or 0)+near("nearChaosInc")}
    local elemental=gear("ele")+(x.eleInc or 0)+near("nearEleInc")
    -- The chest affects enemies near its wearer, independent of the
    -- Knight's presence buffs. Do not write to enemyDB or the saved resists.
    local noEleRes=g.noEleRes and x.enemyNear
    local sum,eleScale=0,0
    for _,k in ipairs({"phys","fire","cold","light","chaos"}) do
        local elem=k~="phys" and k~="chaos"
        local res=elem and ((x.syncCombat and x[k.."Res"]) or x.res) or (k=="phys" and x.reduction or x.chaosRes)
        if elem and noEleRes then res=0 end
        local scale=ratio(inc+gear(k.."Inc")+(elem and elemental or typed[k]))*ratio(-res)
        local added=elem and flat.phys*(gear("gainPhysAsRandom")/3+fromPhys[k])/100
            or k=="chaos" and (flat.fire+flat.cold+flat.light)*(x.elemGainChaos or 0)/100 or 0
        sum=sum+(flat[k]+base*gain[k]/100+added)*scale
        if elem then eleScale=eleScale+scale/3 end
    end
    local hit=sum*critAvg*more*taken
    -- PoB omits a multiplier of exactly 1 (e.g. level 1 bell impact
    -- and level 15 shockwave). Match CalcOffence's native fallback.
    local whirl=hit*(w.baseMultiplier or 1)
    local slam=hit*(impact.levels[bl].baseMultiplier or 1)
    -- Mean of 0..n-1 preceding hits on a fresh bell. Ignore other attackers.
    local q=x.quality*be.qualityStats[1][2]
    local extra=flat.phys*x.ailments*stat(wave,"tempest_bell_physical_damage_%_as_elemental_per_ailment")/100
    local shock=(sum+extra*eleScale)*critAvg*more*taken*(wave.levels[bl].baseMultiplier or 1)*ratio(q*max(0,waves-1)/2)
    local rate=min(100,max(0,x.uptime))/100/period
    local a,d,t=whirl*spins*x.hits*rate,(x.bell and slam or 0)*rate,shock*waves*rate
    return {total=a+d+t,whirlDPS=a,impactDPS=d,waveDPS=t,whirl=whirl,impact=slam,wave=shock,
        wl=wl,bl=bl,crit=chance,bonus=bonus,str=str,iron=iron,inc=inc,speed=speed,steps=steps,base=base,
        turn=turn,drop=drop,time=period,spins=spins,waves=waves,cap=cap,more=more,used=used,link=link,
        dex=attrs.dex,int=attrs.int,scaled=scaled,runeGain=runeGain,noEleRes=noEleRes,rageSpeed=rageSpeed,
        finality=finality,rage=rage,canGainRage=canGainRage,maxRage=maxRage}
end
return M
