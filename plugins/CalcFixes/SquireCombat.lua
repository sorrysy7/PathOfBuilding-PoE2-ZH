-- A private native attack per selected skill. Only the summoning contract,
-- owner transfers and time spent on different actions live in the overlay.
local Engine=LoadModule("Adapter/CalcFixes/SquireEngine")
local Skills=LoadModule("Adapter/CalcFixes/SquireSkills")
local Damage=LoadModule("Adapter/CalcFixes/SquireDamage")
local Combat={}
local min,max,floor,ceil=math.min,math.max,math.floor,math.ceil
local whirl,bell="WhirlingAssaultPlayer","TempestBellPlayer"
local function L(zh,en) return ZhCN.active and zh or en end

local function stat(set,key)
    for _,pair in ipairs(set.constantStats or {}) do if pair[1]==key then return pair[2] end end
end

local function find(plan,id)
    for _,skill in ipairs(plan.skills or {}) do
        if skill.id==id then return skill end
    end
end

-- Prefer the actual primary attack. A manually pinned action must not
-- silently become a different gem after switching sets or importing.
function Combat.choose(plan,items)
    if not plan.action and plan.selectedId==bell and find(plan,whirl) then
        return find(plan,whirl)
    end
    if plan.action or plan.selectedId then
        local chosen=find(plan,plan.action or plan.selectedId)
        if not chosen then return nil,L("所选技能未启用","Selected skill unavailable") end
        return chosen
    end
    local best,score
    for _,e in ipairs(plan.skills or {}) do
        local ok=Skills.fits(e,items)
        local rank=(ok and 8 or 0)+(e.unsupported and 0 or 4)+(e.id==bell and 0 or 2)
            +(e.grantedEffect.levels[e.level] and e.grantedEffect.levels[e.level].cooldown and 0 or 1)
        if not best or rank>score then best,score=e,rank end
    end
    if best then return best end
    -- Only a genuinely empty attack group may use the explicit manual
    -- Assault level retained from v1. Never use it for an unknown skill.
    if plan.x.whirlLv>0 then
        return {id=whirl,level=plan.x.whirlLv,quality=0,grantedEffect=data.skills[whirl],name=data.skills[whirl].name,manual=true}
    end
    return nil,L("请在侍从组加入攻击技能","Socket a Squire attack")
end

local function add(dst,name,kind,value,flags)
    if value and value~=0 then
        dst[#dst+1]=modLib.createMod(name,kind,value,"Squire",flags or 0)
    end
end
local types={Phys="Physical",Fire="Fire",Cold="Cold",Light="Lightning",Chaos="Chaos"}

local function request(plan,items,g,skill,part,used)
    local x=plan.x
    local sq=data.skills.SquireCompanionPlayer.statSets[1]
    local base=sq.levels[x.squireLv]
    if not base or not base[1] or not skill.grantedEffect.statSets[part] then return end
    local mods,enemy,supports={},{},{}
    local function near(k) return x.near and x["near"..k] or 0 end
    local steps=floor(x.life/100)
    local banner=x.banner and x.bannerPct or 0
    local link=x.link and x.linkFire+x.linkPct*x.life/100 or 0
    for _,key in ipairs({"Str","Dex","Int"}) do
        add(mods,key,"BASE",base[1]+x[key:lower()]+x["gem"..key])
    end
    add(mods,"Damage","INC",x.inc+steps*x.heartDmg+near("Inc"))
    add(mods,"Speed","INC",x.speed+near("Speed")+banner+(x.onslaught and 20 or 0)+x.haste,ModFlag.Attack)
    add(mods,"CritChance","INC",x.critInc+steps*x.heartCrit+near("Crit"))
    add(mods,"CritChance","BASE",x.critBase+near("CritBase"))
    add(mods,"CritMultiplier","INC",x.critBonus+near("CritBonus"))
    add(mods,"CritMultiplier","BASE",x.critBonusBase+near("CritBonusBase"))
    add(mods,"NeverCrit","FLAG",x.neverCrit)
    add(mods,"NoCritMultiplier","FLAG",x.noCritBonus)
    add(mods,"PhysicalDamage","INC",x.physInc+near("PhysInc"))
    add(mods,"ElementalDamage","INC",x.eleInc+near("EleInc"))
    add(mods,"ChaosDamage","INC",x.chaosInc+near("ChaosInc"))
    add(mods,"ElementalDamageGainAsChaos","BASE",x.elemGainChaos)
    for key,name in pairs(types) do
        local flat=x["flat"..key]+near(key)+(key=="Fire" and link or 0)
        add(mods,name.."Min","BASE",flat,ModFlag.Attack)
        add(mods,name.."Max","BASE",flat,ModFlag.Attack)
        add(mods,"DamageGainAs"..name,"BASE",x["gain"..key]+near("Gain"..key))
        add(mods,"PhysicalDamageGainAs"..name,"BASE",x["physGain"..key])
    end
    -- The rune line is unparsed in 0.28.0. All other item modifiers go
    -- through CalcSetup, including Dual Wield, Iron Will and attribute tiers.
    add(mods,"DamageGainAsRandom","BASE",near("Gain")+g.runes*g.runeGain)
    add(mods,"Damage","MORE",used*stat(sq,"dynamic_minion_skills_used_in_8_seconds_damage_+%_final"))
    add(mods,"Damage","MORE",x.giant and 20)
    if x.feeding then
        local feeding=data.skills.SupportFeedingFrenzyPlayerTwo.statSets[1]
        add(mods,"Damage","MORE",stat(feeding,"feeding_frenzy_minion_damage_+%_final"))
    end
    add(mods,"Damage","MORE",banner,ModFlag.Attack)
    add(mods,"Condition:CanGainRage","FLAG",g.rageOnHit>0)
    add(mods,"Multiplier:RageStack","BASE",Damage.rageAvailable(x,g) and x.rage)
    local siege=false
    for _,s in ipairs(plan.supports or {}) do
        local enabled=s.id~="SupportFeedingFrenzyPlayerTwo" and (s.id~="SupportVoranasSiege" or x.siege)
        if enabled and not s.unsupported and Skills.proxyAllows(s,skill) then
            supports[#supports+1]=s
            if s.id=="SupportVoranasSiege" then siege=true end
        end
    end
    -- Manual Vorana is available for comparing a support before socketing it.
    if x.siege and not siege then supports[#supports+1]={id="SupportVoranasSiege",level=1} end
    -- Use the engine's own presence gate on the chest override. The
    -- target configuration below always carries its unmodified resists.
    if g.noEleRes and not x.enemyNear then
        add(mods,"Multiplier:enemyDistance","BASE",1000)
        add(enemy,"Multiplier:enemyDistance","BASE",1000)
    end
    add(enemy,"Condition:Isolated","FLAG",x.isolated)
    add(enemy,"Condition:RareOrUnique","FLAG",x.syncCombat and plan.combat and plan.combat.rare)
    add(enemy,"SelfCritChance","BASE",x.weakness)
    add(enemy,"DamageTaken","INC",x.shock+(x.intimidate and 10 or 0))
    add(enemy,"PhysicalDamageReduction","BASE",x.reduction)
    add(enemy,"ChaosResist","BASE",x.chaosRes)
    for _,k in ipairs({"Fire","Cold","Light"}) do
        local res=x.syncCombat and x[k:lower().."Res"] or x.res
        add(enemy,types[k].."Resist","BASE",res)
    end
    local entry=copyTable(skill,true)
    if entry.id==whirl then entry.level=x.whirlLv end
    if entry.id==bell then entry.level,entry.quality=x.bellLv,x.quality end
    return {build=plan.build,level=max(1,plan.build.characterLevel-1),items=items,skill=entry,
        supports=supports,mods=mods,enemyMods=enemy,part=part,link=link}
end

local function execute(req)
    if not req then return nil,L("技能等级或伤害段无效","Invalid level or part") end
    local native,err=Engine.run(req)
    if not native then return nil,L("原版无法计算该动作","Native calculation unavailable"),err end
    return native
end

-- The native engine reports some actions as average damage, others as DPS.
-- TotalDPS already includes both hands. Never multiply it by AverageBurstHits.
local function single(plan,items,g,e,part,cycleUsed)
    local x=plan.x
    local used=cycleUsed or 1
    if not cycleUsed and (plan.extraActions or 0)>0 then
        local seen={[e.id]=true}
        for _,other in ipairs(plan.skills) do
            if not seen[other.id] and Skills.fits(other,items) then
                seen[other.id]=true
                used=min(used+1,1+plan.extraActions)
            end
        end
    end
    local req=request(plan,items,g,e,part,used)
    local native,why,err=execute(req)
    if not native then return nil,why,err end
    local out=native.output
    local uptime=x.uptime/100
    local hit,dot=out.TotalDPS or 0,out.TotalDotDPS or 0
    if hit+dot<=0 or not (out.Time and out.Time>0) then
        return nil,L("此段无可用秒伤，请切换技能段","No DPS for this part")
    end
    return {id=e.id,name=e.name,part=part,partName=e.grantedEffect.statSets[part].label,used=used,
        total=(hit+dot)*uptime,hitDPS=hit*uptime,dotDPS=dot*uptime,link=req.link,
        str=out.Str,dex=out.Dex,int=out.Int,avg=out.AverageDamage or 0,burst=out.AverageBurstDamage or out.AverageDamage or 0,
        hits=out.AverageBurstHits or 1,crit=out.CritChance or 0,bonus=((out.CritMultiplier or 1)-1)*100,
        time=out.Time,speed=out.Speed,level=native.skill.activeEffect.level,supports=native.supports,
        rage=out.Rage or 0,maxRage=out.MaximumRage or 30,canGainRage=Damage.rageAvailable(x,g),
        runeGain=g.runeGain*g.runes,noEleRes=g.noEleRes and x.enemyNear,manual=e.manual}
end

-- Only the action schedule is special to this pair. Every damage component
-- uses the native action and stat set, not the v1 guide's damage formula.
local function cycle(plan,items,g,e,be,used)
    local x=plan.x
    local a,why,err=single(plan,items,g,e,1,used)
    if not a then return nil,why,err end
    local b,turn,drop,impact,shock,bl,waves,cap,lock=nil,a.time,0,0,0,nil,0,0,0
    local spins,period=1,turn
    if be then
        local req=request(plan,items,g,be,2,used)
        b,why,err=execute(req)
        if not b then return nil,why,err end
        local sets=be.grantedEffect.statSets
        local combo=stat(sets[1],"active_skill_required_number_of_combo_stacks")
        -- CastRate is taken before cooldown limits Speed. The cooldown
        -- gates the entire cycle, not time occupied by the placement.
        local rate=b.output.MainHand and b.output.MainHand.CastRate
        drop=rate and rate>0 and 1/rate or b.output.Time
        impact,bl=b.output.AverageDamage,b.skill.activeEffect.level
        lock=combo*g.finalityPerCombo
        spins=max(x.spins,ceil(max(0,lock-drop)/turn+combo/x.hits-1e-9))
        period=max(b.output.Cooldown or 0,turn*spins+drop)
        if period>8 and used==2 then return cycle(plan,items,g,e,be,1) end
        local window=min(stat(sets[1],"base_skill_effect_duration")/1000,turn*spins)
        cap=min(stat(sets[1],"bell_hit_limit"),ceil(window*1000/stat(sets[3],"bell_shockwave_cooldown_ms")),x.hits*spins)
        waves=min(cap,x.waves)
        req.part=3
        add(req.mods,"PhysicalDamageGainAsRandom","BASE",x.ailments*stat(sets[3],"tempest_bell_physical_damage_%_as_elemental_per_ailment"))
        -- 0.28 does not implement quality per preceding bell hit.
        add(req.mods,"Damage","MORE",be.grantedEffect.qualityStats[1][2]*x.quality*max(0,waves-1)/2)
        local w
        w,why,err=execute(req)
        if not w then return nil,why,err end
        shock=w.output.AverageDamage
    end
    local rate=x.uptime/100/period
    a.rotation=true
    a.turn,a.drop,a.time,a.spins,a.waves,a.cap=turn,drop,period,spins,waves,cap
    a.used,a.finality,a.wl,a.bl=used,lock,a.level,bl
    a.whirl,a.impact,a.wave=a.avg,impact,shock
    a.hitDPS,a.dotDPS=nil,nil
    a.whirlDPS,a.impactDPS,a.waveDPS=a.avg*spins*x.hits*rate,impact*rate,shock*waves*rate
    a.total=a.whirlDPS+a.impactDPS+a.waveDPS
    return a
end

-- The tree heatmap may ask for the same Squire thousands of times. Cache
-- compact scalar projections only, scoped to item tab and calculation epoch.
local cache,tab,revision,count={},nil,nil,0
local function cacheKey(plan,items,g,e,part)
    local b=plan.build
    if b.itemsTab~=tab or b.outputRevision~=revision or count>=128 then
        cache,tab,revision,count={},b.itemsTab,b.outputRevision,0
    end
    local t={e.id,part,plan.part or 0,b.characterLevel,g.runes,g.runeGain,plan.extraActions or 0,tostring(plan.combat and plan.combat.rare)}
    local function put(v) t[#t+1]=tostring(v) end
    for key,v in pairs(plan.x) do put(key) put(v) end
    for _,list in ipairs({plan.skills,plan.supports}) do
        for _,entry in ipairs(list) do
            put(entry.id) put(entry.level) put(entry.quality) put(entry.unsupported)
            local gem=entry.gem or {}
            put(gem.corruptLevel) put(gem.skillPart) put(gem.skillStageCount) put(gem.qualityId)
        end
    end
    for slot,item in pairs(items) do
        put(slot) put(item) put(item.modList) put(item.slotModList) put(item.weaponData) put(item.raw)
    end
    return table.concat(t,"\031")
end

function Combat.run(plan,items,g)
    local e,why=Combat.choose(plan,items)
    if not e then return nil,why end
    local ok,reason=Skills.fits(e,items)
    if not ok then return nil,reason end
    local part=plan.action and plan.part or 1
    if e.id==bell then
        return nil,L("风雷钟需要连击，请选旋风击组合","Select Assault for bell cycles")
    end
    local key=cacheKey(plan,items,g,e,part)
    if cache[key] then return cache[key] end
    local r,err
    if e.id==whirl then
        local be=plan.x.bell and find(plan,bell)
        if plan.x.bell and not be and plan.bellMissing then
            be={id=bell,level=plan.x.bellLv,quality=plan.x.quality,grantedEffect=data.skills[bell],name=data.skills[bell].name}
        end
        r,why,err=cycle(plan,items,g,e,be,be and 2 or 1)
    else
        r,why,err=single(plan,items,g,e,part)
        -- Some native gems place a zero-damage setup before the first hit.
        -- Auto may advance to that hit. A user-selected part is always exact.
        if not plan.part then
            for index=2,#e.grantedEffect.statSets do
                if r then break end
                r,why,err=single(plan,items,g,e,index)
            end
        end
    end
    if not r then return nil,why,err end
    if not (r.total>=0 and r.total<math.huge) then return nil,L("伤害数值无效","Invalid damage") end
    cache[key]=r
    count=count+1
    return r
end
return Combat
