-- Read one completed calculation, including an isolated calculator preview.
-- Never build a new skill, change the selected weapon set or reuse another
-- minion's calculated output.
local Skills=LoadModule("Adapter/CalcFixes/SquireSkills")
local function note(out,text)
    out.notes[#out.notes+1]=text
end

local lineKinds={"explicitModLines","implicitModLines","runeModLines","enchantModLines"}
local function activeLine(item,line)
    return not line.disabled and not line.bonded and (not item.CheckModLineVariant or item:CheckModLineVariant(line))
end

-- An ordinary modifier can have the same value and source as the partial
-- Life parse. Reserve its genuine occurrences before filtering one spurious row.
local function scaled(item,name,value)
    local keep=0
    for _,key in ipairs(lineKinds) do
        for _,line in ipairs(item[key] or {}) do
            if not line.extra and activeLine(item,line) then
                for _,m in ipairs(line.modList or {}) do
                    local child=m.name=="MinionModifier" and m.type=="LIST" and m.value.mod
                    if child and child.name==name and child.type=="INC" and child.value==value and not child[1] then
                        keep=keep+1
                    end
                end
            end
        end
    end
    return {value=value,keep=keep}
end
local function partial(excluded,m,child)
    local source=excluded[m.source]
    local entry=child and source and source[child.name]
    if not entry or m.name~="MinionModifier" or child.type~="INC" or child[1] or entry.value~=child.value then return false end
    if entry.keep>0 then entry.keep=entry.keep-1 return false end
    source[child.name]=nil
    return true
end

-- Keep Life-scaled affixes separate so editing Life in the preview works.
-- 0.28 leaves the "per 100 of your maximum Life" suffix unparsed.
local function equipment(player,out)
    local excluded={}
    for _,item in pairs(player.itemList or {}) do
        for _,key in ipairs(lineKinds) do
            for _,line in ipairs(item[key] or {}) do
                if activeLine(item,line) then
                    local text=(line.line or ""):lower()
                    local dmg=tonumber(text:match("^minions deal (%d+)%% increased damage per 100 of your maximum life$"))
                    local crit=tonumber(text:match("^minions have (%d+)%% increased critical hit chance per 100 of your maximum life$"))
                    local gain=tonumber(text:match("^companions in your presence gain (%d+)%% of damage as extra damage of a random element$"))
                    -- Fall back only on unparsed Presence lines. A future full
                    -- parse must not duplicate a native ExtraAura entry.
                    if line.extra or not line.modList or not line.modList[1] then
                        if gain then out.nearGain=(out.nearGain or 0)+gain end
                        local chaos=tonumber(text:match("^companions in your presence gain (%d+)%% of damage as extra chaos damage$"))
                        if chaos then out.nearGainChaos=(out.nearGainChaos or 0)+chaos end
                    end
                    if dmg or crit then
                        if dmg then out.heartDmg=(out.heartDmg or 0)+dmg end
                        if crit then out.heartCrit=(out.heartCrit or 0)+crit end
                        if item.modSource then
                            local src=excluded[item.modSource] or {}
                            excluded[item.modSource]=src
                            local name=dmg and "Damage" or "CritChance"
                            src[name]=scaled(item,name,dmg or crit)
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
local ownerStats={"MinionModifier","ExtraAura","StrengthAddedToCompanions","StrengthAddedToMinions",
    "HalfStrengthAddedToMinions","DexterityAddedToCompanions","DexterityAddedToMinions","Magnitude","AuraEffect"}
local damageTypes={Phys="Physical",Fire="Fire",Cold="Cold",Light="Lightning",Chaos="Chaos"}

local function modifiers(env,out,excluded)
    local owner=new("ModDB"):ModDB()
    -- The standalone rotation applies the banner only when explicitly in range.
    local banner=data.skills.WarBannerPlayer
    local source=banner and banner.modSource or "Skill:WarBannerPlayer"
    -- getMiscCalculator reuses a parent DB with config and baseline modifiers.
    -- Match ModDB:List traversal. Never append to the original or its parent.
    local layer=env.modDB
    while layer and layer.mods do
        for _,name in ipairs(ownerStats) do
            for _,m in ipairs(layer.mods[name] or {}) do
                local child=m.type=="LIST" and m.value.mod
                if m.source~=source and (not child or child.source~=source) and static(m)
                        and not partial(excluded,m,child) then
                    if not child or static(child) then
                        owner:AddMod(m)
                    elseif name=="MinionModifier" and child.name=="Damage" and child.type=="INC"
                            and not child[2] and child[1].type=="Multiplier" and child[1].actor=="player"
                            and child[1].var=="IdolsInEquipment" then
                        -- Idolatry counts the Knight's socketed idols. Resolve
                        -- only this equipment counter on a disposable copy.
                        local copy=copyTable(m)
                        copy.value.mod[1]=nil
                        copy.value.mod.value=child.value*env.modDB:GetMultiplier("IdolsInEquipment")
                        owner:AddMod(copy)
                    end
                end
            end
        end
        layer=layer.parent
    end
    local skill=data.skills.SquireCompanionPlayer
    local summoner={skillTypes=skill and skill.skillTypes or {[SkillType.Companion]=true,[SkillType.Minion]=true}}
    local attack={flags=ModFlag.Attack+ModFlag.Hit+ModFlag.Melee+ModFlag.Area,keywordFlags=KeywordFlag.Attack+KeywordFlag.Hit,
        skillTypes={[SkillType.Attack]=true,[SkillType.Melee]=true,[SkillType.Area]=true,[SkillType.Hit]=true}}
    local function isolate(name,cfg)
        local db=new("ModDB"):ModDB()
        for _,row in ipairs(owner:List(cfg,name)) do
            if row.mod and not row.type then db:AddMod(row.mod) end
        end
        return db
    end
    local minion=isolate("MinionModifier",summoner)
    local nearby=isolate("ExtraAura",nil)
    local function bonuses(db,near)
        local function field(key)
            if near then return "near"..key:sub(1,1):upper()..key:sub(2) end
            return key
        end
        out[field("inc")]=db:Sum("INC",attack,"Damage")
        out[field("speed")]=db:Sum("INC",attack,"Speed")
        out[near and "nearCrit" or "critInc"]=db:Sum("INC",attack,"CritChance")
        out[field("critBase")]=db:Sum("BASE",attack,"CritChance")
        out[field("critBonus")]=db:Sum("INC",attack,"CritMultiplier")
        out[field("critBonusBase")]=db:Sum("BASE",attack,"CritMultiplier")
        out[field("physInc")]=db:Sum("INC",attack,"PhysicalDamage")
        out[field("eleInc")]=db:Sum("INC",attack,"ElementalDamage")
        out[field("chaosInc")]=db:Sum("INC",attack,"ChaosDamage")
        for key,typ in pairs(damageTypes) do
            out[(near and "near" or "flat")..key]=db:Sum("BASE",attack,typ.."Min",typ.."Max")/2
            local gain=field("gain"..key)
            out[gain]=(out[gain] or 0)+db:Sum("BASE",attack,"DamageGainAs"..typ)
        end
    end
    bonuses(minion,false)
    bonuses(nearby,true)
    out.giant=minion:Flag(nil,"Gigantic") or false
    out.neverCrit=minion:Flag(attack,"NeverCrit") or false
    out.noCritBonus=minion:Flag(attack,"NoCritMultiplier") or false
    out.elemGainChaos=minion:Sum("BASE",attack,"ElementalDamageGainAsChaos")
    local random=nearby:Sum("BASE",attack,"DamageGainAsRandom")
    if random~=0 then out.nearGain=(out.nearGain or 0)+random end
    for _,key in ipairs({"Fire","Cold","Light"}) do
        out["physGain"..key]=minion:Sum("BASE",attack,"PhysicalDamageGainAs"..damageTypes[key])
    end
    -- Mirror initMinion's independent sharing flags. The Knight's INT has
    -- no such flag. Only explicit flat minion modifiers can grant it here.
    local function granted(stat,name)
        local value=minion:Sum("BASE",nil,stat)
        local own=env.player.output[stat] or 0
        if name then
            if owner:Flag(summoner,name.."AddedToCompanions") then value=value+own end
            if owner:Flag(summoner,name.."AddedToMinions") then value=value+own end
        end
        if stat=="Str" and owner:Flag(summoner,"HalfStrengthAddedToMinions") then
            value=value+math.floor(own/2+0.5)
        end
        if value~=0 then return value end
    end
    out.str=granted("Str","Strength")
    out.dex=granted("Dex","Dexterity")
    out.int=granted("Int")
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
    local quality=effect.quality or 0
    out.gemStr,out.gemDex,out.gemInt=quality,quality,quality
    for index,gem in ipairs(skill.socketGroup and skill.socketGroup.gemList or {}) do
        local entry=Skills.entry(gem,index)
        if entry then
            local list=entry.support and out.supports or out.skills
            list[#list+1]=entry
            if entry.unsupported then note(out,entry.name.." · "..entry.unsupported) end
            if entry.id=="WhirlingAssaultPlayer" then out.whirlLv=entry.level
            elseif entry.id=="TempestBellPlayer" then
                out.bellLv=entry.level
                out.quality=gem.quality
                out.bell=true
            elseif entry.support and not entry.unsupported and (stats(entry).gain_x_rage_on_melee_hit or 0)>0 then
                -- All Rage tiers grant stacks. The native support adds
                -- conditional attack speed only for the appropriate tier.
                out.rageSupport=true
            elseif entry.id=="SupportFeedingFrenzyPlayerTwo" then out.feeding=true
            elseif entry.id=="SupportVoranasSiege" then out.siege=true end
        end
        if per and gem.enabled~=false and gem.skillId~="SquireCompanionPlayer" then
            -- SkillsTab sets the equip requirements of supports to zero.
            -- The gem definition retains their actual attribute colours.
            local def=gem.gemData or gem
            local str,dex,int=(def.reqStr or 0)>0,(def.reqDex or 0)>0,(def.reqInt or 0)>0
            local count=(str and 1 or 0)+(dex and 1 or 0)+(int and 1 or 0)
            local amount=per*(count==1 and 2 or 1)
            if str then out.gemStr=out.gemStr+amount end
            if dex then out.gemDex=out.gemDex+amount end
            if int then out.gemInt=out.gemInt+amount end
        end
    end
end

local function activeEffect(skill,env)
    local group=skill and skill.socketGroup
    if group then
        if group.enabled==false then return end
        -- usingSkillSet reflects the Items tab and is shared across trial
        -- environments. The group's own set flags are authoritative when set.
        local allowed=env.weaponSet and group["set"..env.weaponSet]
        if allowed==false or (allowed==nil and group.usingSkillSet and group.usingSkillSet~=env.weaponSet) then return end
    end
    return skill and skill.activeEffect and skill.activeEffect.grantedEffect
end

local function environment(build,override)
    if override~=nil then return override end
    return build and build.calcsTab and build.calcsTab.mainEnv
end

-- A group can contain the summon and multiple active attack gems. Match the
-- selected skill's socket group even when the selected gem is an attack.
local function selected(env)
    local player=env and env.player
    if not player then return nil,false end
    local main=player.mainSkill
    local first,hasNative
    for _,skill in ipairs(player.activeSkillList or {}) do
        local ge=activeEffect(skill,env)
        if ge and ge.id=="SquireCompanionPlayer" then
            if main and (skill==main or main.socketGroup and skill.socketGroup==main.socketGroup) then
                local id=activeEffect(main,env) and Skills.primaryId(main)
                if id=="SquireCompanionPlayer" then return skill,not not skill.minion,true end
                return skill,not not skill.minion,id~=nil,id
            end
            first=first or skill
            if skill.minion then hasNative=true end
        end
    end
    return first,not not hasNative
end

local function native(build,envOverride)
    local _,hasNative=selected(environment(build,envOverride))
    return hasNative
end

-- Mirror CalcOffence's target resistance, before the attacker's penetration
-- or skill-specific overrides. The Knight's own hit is not the Squire's.
local function resistance(enemy,input,kind)
    local name=kind.."Resist"
    local shared=kind~="Chaos" and "ElementalResist" or nil
    local value=enemy:Override(nil,name)
    if not value then
        value=enemy:Sum("BASE",nil,name,shared)*math.max(0,calcLib.mod(enemy,nil,name,shared))
    end
    local cap=data.misc.EnemyMaxResist
    if not enemy:Flag(nil,"DoNotChangeMaxResFromConfig") then
        cap=math.min(data.misc.MaxResistCap,math.max(cap,input["enemy"..name] or cap))
    end
    return math.max(data.misc.ResistFloor,math.min(cap,value))
end

local function fromSource(db,typ,name,source)
    local amount=0
    for _,row in ipairs(db:Tabulate(typ,nil,name)) do
        if row.mod.source==source then amount=amount+row.value end
    end
    return amount
end

-- Keep target conditions separate from self buffs. Unset inputs leave F6's
-- manual scenario intact. A planted banner does not establish range, nor
-- does LinkedToMinion identify which minion the player chose.
local function combat(env,out)
    local input=env.configInput or {}
    local values={}
    local state={values=values,
        banner=out.bannerPct~=nil and env.modDB:GetCondition("BannerPlanted") or false,
        link=out.linkFire~=nil and out.linkPct~=nil}
    if env.mode_combat~=false and input.minionBuffOnslaught then values.onslaught=true end
    local enemy=env.enemyDB
    if not enemy or env.mode_effective==false then return state end
    state.rare=enemy:GetCondition("RareOrUnique") or false
    if enemy:GetCondition("Isolated") then values.isolated=true end
    if enemy:GetCondition("Intimidated") or enemy:GetCondition("Party:Intimidated") then values.intimidate=true end
    if enemy:GetCondition("Shocked") then
        -- Take only the active, stack-adjusted Shock row, never every
        -- DamageTaken modifier (which includes Intimidate separately).
        values.shock=fromSource(enemy,"INC","DamageTaken","Shock")
    end
    if enemy:GetCondition("ApplyCriticalWeakness") then
        values.weakness=math.min(10,fromSource(enemy,"BASE","SelfCritChance","Critical Weakness"))
    end
    -- Presets can supply a real target value of zero (e.g. boss chaos
    -- resistance). Keep it distinct from a blank field on a custom enemy.
    local function configured(key)
        return input[key]~=nil or env.configPlaceholder and env.configPlaceholder[key]~=nil
    end
    -- Armour varies per hit. Only the target's fixed reduction is portable.
    local reduction=enemy:Sum("BASE",nil,"PhysicalDamageReduction")
    if reduction~=0 or configured("enemyPhysicalReduction") then
        values.reduction=math.max(-data.misc.NegArmourDmgBonusCap,math.min(data.misc.EnemyPhysicalDamageReductionCap,reduction))
    end
    local fire,cold,light=resistance(enemy,input,"Fire"),resistance(enemy,input,"Cold"),resistance(enemy,input,"Lightning")
    if fire~=cold or fire~=light then
        values.res=0
        state.fireRes,state.coldRes,state.lightRes=fire,cold,light
    elseif fire~=0 or configured("enemyFireResist") or configured("enemyColdResist") or configured("enemyLightningResist") then
        values.res=fire
    end
    local chaos=resistance(enemy,input,"Chaos")
    if chaos~=0 or configured("enemyChaosResist") then values.chaosRes=chaos end
    return state
end

local function read(build,envOverride)
    local out={notes={},skills={},supports={},native=false,selected=false,found=false,bell=false,feeding=false,siege=false,rageSupport=false}
    out.build=build
    local env=environment(build,envOverride)
    local player=env and env.player
    if not (player and player.output and env.modDB and env.modDB.mods) then
        note(out,"请等当前角色完成计算后再读取。")
        return out
    end
    local chosen,hasNative,isSelected,selectedId=selected(env)
    out.native,out.selected,out.selectedId=hasNative,not not isSelected,selectedId
    if chosen then squire(out,chosen) end
    out.life=player.output.Life
    local owner=modifiers(env,out,equipment(player,out))
    for _,skill in ipairs(player.activeSkillList or {}) do
        local effect=skill.activeEffect
        local ge=activeEffect(skill,env)
        if ge then
            if ge.id=="HolyflameLinkPlayer" then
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
    elseif #out.skills==0 then note(out,"侍从组未读到启用的主动技能。") end
    if out.found and not out.native then out.combat=combat(env,out) end
    note(out,"可同步敌方配置和召唤物猛攻。侍从是否在场、处于战旗范围或被圣焰羁绊请自行确认。")
    return out
end
return {read=read,native=native}
