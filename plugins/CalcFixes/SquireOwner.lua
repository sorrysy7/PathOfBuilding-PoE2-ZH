-- Read the last completed main calculation only. Never build a new skill,
-- change the selected weapon set or reuse another minion's calculated output.
local function note(out,text)
    out.notes[#out.notes+1]=text
end

-- Keep Life-scaled affixes separate so editing Life in the preview works.
-- 0.26 leaves the "per 100 of your maximum Life" suffix unparsed.
local function equipment(player,out)
    local excluded={}
    for _,item in pairs(player.itemList or {}) do
        for _,key in ipairs({"explicitModLines","implicitModLines","runeModLines","enchantModLines"}) do
            for _,line in ipairs(item[key] or {}) do
                if not line.disabled and not line.bonded and (not item.CheckModLineVariant or item:CheckModLineVariant(line)) then
                    local text=(line.line or ""):lower()
                    local dmg=tonumber(text:match("^minions deal (%d+)%% increased damage per 100 of your maximum life$"))
                    local crit=tonumber(text:match("^minions have (%d+)%% increased critical hit chance per 100 of your maximum life$"))
                    local gain=tonumber(text:match("^companions in your presence gain (%d+)%% of damage as extra damage of a random element$"))
                    if gain then out.nearGain=(out.nearGain or 0)+gain end
                    if dmg or crit then
                        if dmg then out.heartDmg=(out.heartDmg or 0)+dmg end
                        if crit then out.heartCrit=(out.heartCrit or 0)+crit end
                        if item.modSource then
                            local src=excluded[item.modSource] or {}
                            excluded[item.modSource]=src
                            src[dmg and "Damage" or "CritChance"]=dmg or crit
                        end
                    end
                end
            end
        end
    end
    return excluded
end

-- Only unconditional records and skill-type filters are safe to evaluate
-- without a real Squire actor. In particular, do not inherit the player's
-- charges, gear checks, conditional buffs or the main skill's temporary mods.
local function static(mod)
    for _,tag in ipairs(mod) do
        if tag.type~="SkillType" then return false end
    end
    return true
end
local function modifiers(env,out,excluded)
    local owner=new("ModDB"):ModDB()
    -- The standalone rotation applies the banner only when the Squire is
    -- explicitly in range. Never fold the same aura into its base speed.
    local banner=data.skills.WarBannerPlayer
    local source=banner and banner.modSource or "Skill:WarBannerPlayer"
    for _,name in ipairs({"MinionModifier","ExtraAura","StrengthAddedToCompanions","Magnitude","AuraEffect"}) do
        for _,m in ipairs(env.modDB.mods[name] or {}) do
            local child=m.type=="LIST" and m.value.mod
            local skip=excluded[m.source]
            if m.source~=source and (not child or child.source~=source) and
                static(m) and (not child or static(child)) and
                not (child and skip and skip[child.name]==child.value) then
                owner:AddMod(m)
            end
        end
    end
    local skill=data.skills.SquireCompanionPlayer
    local summoner={skillTypes=skill and skill.skillTypes or {[SkillType.Companion]=true,[SkillType.Minion]=true}}
    local attack={flags=ModFlag.Attack+ModFlag.Hit+ModFlag.Melee+ModFlag.Area,keywordFlags=KeywordFlag.Attack+KeywordFlag.Hit,
        skillTypes={[SkillType.Attack]=true,[SkillType.Melee]=true,[SkillType.Area]=true}}
    local function isolate(name,cfg)
        local db=new("ModDB"):ModDB()
        for _,row in ipairs(owner:List(cfg,name)) do
            if row.mod and not row.type then db:AddMod(row.mod) end
        end
        return db
    end
    local minion=isolate("MinionModifier",summoner)
    local nearby=isolate("ExtraAura",nil)
    out.inc=minion:Sum("INC",attack,"Damage")
    out.speed=minion:Sum("INC",attack,"Speed")
    out.critInc=minion:Sum("INC",attack,"CritChance")
    out.giant=minion:Flag(nil,"Gigantic") or false
    out.gainCold=minion:Sum("BASE",attack,"DamageGainAsCold")
    out.gainChaos=minion:Sum("BASE",attack,"DamageGainAsChaos")
    out.nearInc=nearby:Sum("INC",attack,"Damage")
    out.nearSpeed=nearby:Sum("INC",attack,"Speed")
    out.nearCrit=nearby:Sum("INC",attack,"CritChance")
    out.nearFire=nearby:Sum("BASE",attack,"FireMin","FireMax")/2
    out.nearLight=nearby:Sum("BASE",attack,"LightningMin","LightningMax")/2
    if owner:Flag(summoner,"StrengthAddedToCompanions") then out.str=env.player.output.Str end
    return owner
end

local function stats(effect)
    local result={}
    local set=effect.grantedEffect.statSets and effect.grantedEffect.statSets[1]
    if set then
        local row=set.levels and set.levels[effect.level]
        for i,key in ipairs(set.stats or {}) do result[key]=row and row[i] end
        for _,pair in ipairs(set.constantStats or {}) do result[pair[1]]=pair[2] end
    end
    return result
end

local function squire(out,skill)
    local effect=skill.activeEffect
    out.found=true
    out.squireLv=effect.level
    local per=stats(effect).mercenary_companion_attributes_per_socketed_gem_of_attribute
    out.gemStr=effect.quality or 0
    for _,gem in ipairs(skill.socketGroup and skill.socketGroup.gemList or {}) do
        local id=gem.skillId or gem.gemData and gem.gemData.grantedEffectId
        if gem.enabled~=false and id~="SquireCompanionPlayer" then
            if id=="WhirlingAssaultPlayer" then out.whirlLv=gem.level
            elseif id=="TempestBellPlayer" then
                out.bellLv=gem.level
                out.quality=gem.quality
                out.bell=true
            elseif id=="SupportFeedingFrenzyPlayerTwo" then out.feeding=true
            elseif id=="SupportVoranasSiege" then out.siege=true end
            if per and (gem.reqStr or 0)>0 then
                local dual=(gem.reqDex or 0)>0 or (gem.reqInt or 0)>0
                out.gemStr=out.gemStr+per*(dual and 1 or 2)
            end
        end
    end
end

local function activeEffect(skill,env)
    local group=skill.socketGroup
    if group and (group.enabled==false or (group.usingSkillSet and group.usingSkillSet~=env.weaponSet)) then return end
    return skill.activeEffect and skill.activeEffect.grantedEffect
end

-- A minion gem tag alone does not supply an actor. Defer when the engine
-- actually creates a Squire, including when a second active copy owns it.
local function native(build)
    local env=build and build.calcsTab and build.calcsTab.mainEnv
    for _,skill in ipairs(env and env.player and env.player.activeSkillList or {}) do
        local ge=activeEffect(skill,env)
        if ge and ge.id=="SquireCompanionPlayer" and skill.minion then return true end
    end
    return false
end

local function read(build)
    local out={notes={},native=false,found=false,bell=false,feeding=false,siege=false}
    local tab=build and build.calcsTab
    local env=tab and tab.mainEnv
    local player=env and env.player
    if not (player and player.output and env.modDB and env.modDB.mods) then
        note(out,"请等当前角色完成计算后再读取。")
        return out
    end
    out.native=native(build)
    out.life=player.output.Life
    local owner=modifiers(env,out,equipment(player,out))
    for _,skill in ipairs(player.activeSkillList or {}) do
        local effect=skill.activeEffect
        local ge=activeEffect(skill,env)
        if ge then
            if ge.id=="SquireCompanionPlayer" and not out.found then
                squire(out,skill)
            elseif ge.id=="HolyflameLinkPlayer" then
                local s=stats(effect)
                local lo,hi=s.flame_link_minimum_fire_attack_damage,s.flame_link_maximum_fire_attack_damage
                if lo and hi then out.linkFire=(lo+hi)/2 end
                out.linkPct=s["flame_link_added_fire_attack_damage_from_life_%"]
            elseif ge.id=="WarBannerPlayer" then
                local s=stats(effect)
                local pct=s["base_skill_buff_attack_damage_+%_final_to_apply"]
                if pct and pct==s["base_skill_buff_banner_attack_speed_+%_to_apply"] then
                    local cfg={skillTypes=ge.skillTypes}
                    local aura=1+owner:Sum("INC",cfg,"AuraEffect")/100
                    local mag=1+owner:Sum("INC",cfg,"Magnitude")/100
                    out.bannerPct=math.floor(pct*aura*mag+1e-7)
                end
            end
        end
    end
    if not out.found then note(out,"当前武器组未找到启用的召唤侍从。")
    elseif not out.whirlLv or not out.bellLv then note(out,"侍从组未读全旋风击、风雷钟，请核对技能。") end
    note(out,"只读取可识别的常驻词缀及在场加成，侍从自穿装备和战斗条件需另行确认。")
    return out
end
return {read=read,native=native}
