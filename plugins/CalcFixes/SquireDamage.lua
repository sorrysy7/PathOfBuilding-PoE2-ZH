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
        linkFire=62.5, linkPct=2, bannerPct=30,
        whirlLv=21, bellLv=21, quality=20, feeding=true, giant=true, siege=true,
        near=true, link=true, isolated=false, banner=false, intimidate=false, onslaught=false,
        weakness=0, haste=0, shock=0, res=0, chaosRes=0, reduction=0,
        levels=false, bell=true, hits=6, spins=1, waves=3, uptime=100, ailments=0,
    }
end

function M.owner(o)
    local x=M.example()
    for k,v in pairs(x) do
        if type(v)==type(o[k]) then x[k]=o[k]
        elseif k~="squireLv" and k~="whirlLv" and k~="bellLv" and k~="hits" and k~="spins"
            and k~="waves" and k~="uptime" and k~="bell" then
            if type(v)=="boolean" then x[k]=false else x[k]=0 end
        end
    end
    return x
end

local function stat(set,key)
    for _,row in ipairs(set.constantStats) do if row[1]==key then return row[2] end end
end

local function ratio(x) return max(0,1+x/100) end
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
    local spins=x.bell and max(x.spins,ceil(combo/x.hits)) or 1
    local str=floor((s[1]+x.str+x.gemStr+gear("str"))*ratio(gear("strInc")))
    local iron=g.crown and g.iron and floor(str/2) or 0
    local steps=floor(x.life/100)
    local inc=x.inc+steps*x.heartDmg+near("nearInc")+gear("inc")+iron+(g.crown and gear("spell") or 0)
    local banner=x.banner and x.bannerPct or 0
    local speed=x.speed+near("nearSpeed")+gear("speed")+banner+(x.onslaught and 20 or 0)+x.haste
    if speed<=-100 then return nil,"speed" end
    local turn=(1/g.aps+w.additionalAttackTime)/ratio(speed)
    local drop=x.bell and 1/(g.aps*ratio(b.attackSpeedMultiplier)*ratio(speed)) or 0
    local period=max(x.bell and b.cooldown or 0,turn*spins+drop)
    -- Clock starts just after placing the previous bell. Only successful
    -- enemy Strikes pay for the next one. Do not count a hit on the bell
    -- as a combo point. One bell at a time, no overlapping copies.
    local interval=stat(wave,"bell_shockwave_cooldown_ms")/1000
    local window=min(stat(bell,"base_skill_effect_duration")/1000,turn*spins)
    local cap=x.bell and min(stat(bell,"bell_hit_limit"),ceil(window/interval),x.hits*spins) or 0
    local waves=min(cap,x.waves)
    local critInc=x.critInc+steps*x.heartCrit+near("nearCrit")+gear("critInc")
    local chance=min(100,max(0,(gear("crit")+gear("critBase"))*ratio(critInc)+x.weakness))
    local bonus=g.maligaro and 250 or (100+gear("critBonus"))
    local critAvg=1+chance*bonus/10000
    local used=1+(x.bell and period<=8 and 1 or 0)
    local perSkill=stat(sq.statSets[1],"dynamic_minion_skills_used_in_8_seconds_damage_+%_final")
    local more=ratio(used*perSkill)*(x.giant and 1.2 or 1)*(x.feeding and 1.35 or 1)
        *(x.siege and x.isolated and 1.25 or 1)*ratio(banner)
    local taken=ratio(x.shock+(x.intimidate and 10 or 0))
    local link=x.link and x.linkFire+x.linkPct*x.life/100 or 0
    local flat={phys=gear("phys"),fire=gear("fire")+near("nearFire")+link,
        cold=gear("cold"),light=gear("light")+near("nearLight"),chaos=gear("chaos")}
    local base=flat.phys+flat.fire+flat.cold+flat.light+flat.chaos
    -- Gains use the same unscaled base, never other gains. The random element
    -- contributes ONCE. Grouping elemental resistances assumes equal resists.
    local random=(gear("gain")+near("nearGain"))/3
    local gain={phys=gear("gainPhys"),fire=gear("gainFire")+random,
        cold=gear("gainCold")+x.gainCold+random,light=gear("gainLight")+random,
        chaos=gear("gainChaos")+x.gainChaos}
    local sum,eleScale=0,0
    for _,k in ipairs({"phys","fire","cold","light","chaos"}) do
        local elem=k~="phys" and k~="chaos"
        local res=elem and x.res or (k=="phys" and x.reduction or x.chaosRes)
        local scale=ratio(inc+gear(k.."Inc")+(elem and gear("ele") or 0))*ratio(-res)
        local added=elem and flat.phys*gear("gainPhysAsRandom")/300 or 0
        sum=sum+(flat[k]+base*gain[k]/100+added)*scale
        if elem then eleScale=eleScale+scale/3 end
    end
    local hit=sum*critAvg*more*taken
    local whirl=hit*w.baseMultiplier
    local slam=hit*impact.levels[bl].baseMultiplier
    -- Mean of 0..n-1 preceding hits on a fresh bell. Ignore other attackers.
    local q=x.quality*be.qualityStats[1][2]
    local extra=flat.phys*x.ailments*stat(wave,"tempest_bell_physical_damage_%_as_elemental_per_ailment")/100
    local shock=(sum+extra*eleScale)*critAvg*more*taken*wave.levels[bl].baseMultiplier*ratio(q*max(0,waves-1)/2)
    local rate=min(100,max(0,x.uptime))/100/period
    local a,d,t=whirl*spins*x.hits*rate,(x.bell and slam or 0)*rate,shock*waves*rate
    return {total=a+d+t,whirlDPS=a,impactDPS=d,waveDPS=t,whirl=whirl,impact=slam,wave=shock,
        wl=wl,bl=bl,crit=chance,bonus=bonus,str=str,iron=iron,inc=inc,speed=speed,steps=steps,base=base,
        turn=turn,drop=drop,time=period,spins=spins,waves=waves,cap=cap,more=more,used=used,link=link}
end
return M
