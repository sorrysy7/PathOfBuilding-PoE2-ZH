-- Exact 0.28.0 tree lines only. Read by ConditionalGains before loading the
-- tree. Each returned list belongs to one node, not to all skills or all builds.
return function(add)
    local function cond(var,neg) return {type="Condition",var=var,neg=neg} end
    local function enemy(var) return {type="ActorCondition",actor="enemy",var=var} end
    local function skill(name,neg) return {type="SkillType",skillType=assert(SkillType[name],name),neg=neg} end
    local function stat(name,kind,value,...)
        return modLib.createMod(name,kind,value,cond("ZhConditionalGains"),...)
    end
    local function flagged(name,kind,value,flags,keywords,...)
        return modLib.createMod(name,kind,value,"",flags,keywords,cond("ZhConditionalGains"),...)
    end
    local function actor(who,name,kind,value,inner,...)
        local mod=modLib.createMod(name,kind,value)
        if inner then mod[1]=cond(inner) end
        return stat(who.."Modifier","LIST",{mod=mod},...)
    end
    local function check(line,name,kind,num,key,...)
        add(line,stat(name,kind,num,cond(key),...))
    end
    local function noCrit(line,inner,...)
        add(line,actor("Enemy","NeverCrit","FLAG",true,inner,...),
            actor("Enemy","Condition:NeverCrit","FLAG",true,inner,...))
    end
    local function consume(line,mode,name,kind,num,keywords,...)
        add(line,flagged(name,kind,num,0,keywords,cond(mode),skill("CannotConsumeCharges",true),
            cond("CannotConsumeCharges",true),...))
    end
    for _,element in ipairs({"Cold","Fire","Lightning"}) do
        consume("Skills that have consumed a Frenzy Charge Gain 15% of Damage as Extra "..element.." Damage",
            "ZhSkillConsumedFrenzy","DamageGainAs"..element,"BASE",15,0,skill("SkillConsumesFrenzyChargesOnUse"))
    end
    consume("Spells which do not already consume Power Charges consume a Power Charge if able to deal 40% more Damage",
        "ZhPowerSpent","Damage","MORE",40,KeywordFlag.Spell,skill("Spell"),skill("SkillConsumesPowerChargesOnUse",true))
    local heat={}
    for _,id in ipairs({"ClusterGrenadePlayer","ExplosiveGrenadePlayer","IncendiaryShotPlayer"}) do
        -- Only skills whose every stat set explicitly consumes Heat.
        local gem=data.skills[id]
        local all=gem and gem.statSets and #gem.statSets>0
        for _,part in ipairs(gem and gem.statSets or {}) do
            local found=false
            for _,row in ipairs(part.constantStats or {}) do
                if row[1]=="consume_X_heat_on_skill_use" and row[2]>0 then found=true end
            end
            all=all and found
        end
        if all then heat[#heat+1]=stat("DamageGainAsFire","BASE",15,cond("ZhSpentHeat"),{type="SkillId",skillId=id}) end
    end
    if #heat>0 then add("Skills consuming Heat Gain 15% of Damage as Extra Fire damage",unpack(heat)) end
    check("Bone Spells remove 1 Defiler if able to gain 30% increased Critical Hit Chance",
        "CritChance","INC",30,"ZhSpentDefiler",skill("Spell"),skill("Bone"))

    local function empowered(line,name,kind,value)
        add(line,flagged(name,kind,value,ModFlag.Attack,0,cond("Empowered")))
    end
    empowered("Empowered Attacks Gain 15% of Physical Damage as Extra Fire damage","PhysicalDamageGainAsFire","BASE",15)
    empowered("Empowered Attacks Gain 16% of Damage as Extra Cold Damage","DamageGainAsCold","BASE",16)
    empowered("Empowered Attacks have 50% increased Stun Buildup","EnemyHeavyStunBuildup","INC",50)
    empowered("20% increased Freeze Buildup with Empowered Attacks","EnemyFreezeBuildup","INC",20)
    check("100% increased Stun Threshold during Empowered Attacks","StunThreshold","INC",100,"ZhDuringEmpowered")
    for _,n in ipairs({8,15,20,30}) do
        check(n.."% increased Damage with Ambushing Skills","Damage","INC",n,"ZhAmbush")
    end
    check("40% increased Critical Damage Bonus with Ambushing Skills","CritMultiplier","INC",40,"ZhAmbush")
    check("20% increased Immobilisation Buildup with Ambushing Skills","EnemyImmobilisationBuildup","INC",20,"ZhAmbush")
    check("16% increased Damage if you've inflicted a Damaging Ailment in the past 8 seconds","Damage","INC",16,"ZhDamaging8")
    check("16% increased Damage if your Hits have Extracted Impale in the past 8 seconds","Damage","INC",16,"ZhExtract8")
    check("Deal 20% more Damage for 8 seconds when you are Hit by an Enemy when on Low Life","Damage","MORE",20,"ZhLowHit8")
    add("25% increased Magnitude of Bleeding you inflict if you have consumed Bleeding Recently",
        flagged("AilmentMagnitude","INC",25,0,KeywordFlag.Bleed,cond("ZhConsumedBleed")))
    add("Successfully Parrying a Melee Hit grants 40% increased damage to your next Projectile Attack",
        flagged("Damage","INC",40,bit.bor(ModFlag.Attack,ModFlag.Projectile),0,cond("ZhNextProjectile")))
    add("Successfully Parrying a Projectile Hit grants 40% increased Damage to your next Melee Attack",
        flagged("Damage","INC",40,bit.bor(ModFlag.Attack,ModFlag.Melee),0,cond("ZhNextMelee")))
    for _,n in ipairs({25,50}) do
        add(n.."% chance for Projectiles to Pierce Enemies within 3m distance of you",
            flagged("PierceChance","BASE",n,ModFlag.Projectile,0,cond("Effective"),
                {type="MultiplierThreshold",var="enemyDistance",threshold=30,upper=true}))
    end
    add("40% increased Projectile Damage with Spears while there are no Enemies within 3m",
        flagged("Damage","INC",40,bit.bor(ModFlag.Spear,ModFlag.Projectile,ModFlag.Hit),0,cond("ZhClear3m"),
            {type="MultiplierThreshold",var="enemyDistance",threshold=31}))
    check("+15 maximum Rage if you've used a Skill that Requires Glory in the past 20 seconds","MaximumRage","BASE",15,"ZhGlory20")
    check("Fragment Skills fire 3 additional Projectiles if no Fragments have been triggered Recently",
        "ProjectileCount","BASE",3,"ZhNoFragments",skill("Fragment"))

    add("Projectile Attacks have a 12% chance to fire two additional Projectiles while moving",
        flagged("TwoAdditionalProjectilesChance","BASE",12,bit.bor(ModFlag.Attack,ModFlag.Projectile),0,cond("Moving")))
    check("5% increased Movement Speed Penalty from using Skills while moving","MovementSpeedPenalty","INC",5,"Moving")
    check("Skills detonated by Detonators deal 20% more Damage","Damage","MORE",20,"ZhDetonated",skill("DetonatesAfterTime"))

    -- The trap text describes alternatives. These bonuses belong to the
    -- triggered skill and must not increase every hit by the character.
    local function trap(line,order,name,kind,value)
        add(line,stat(name,kind,value,cond(order),skill("TriggeredByTrap")))
    end
    trap("First Trap: 11% chance for Damage with Hits to be Lucky","ZhTrap1","LuckyHitsChance","BASE",11)
    trap("Second Trap: 33% chance for Damage with Hits to be Lucky","ZhTrap2","LuckyHitsChance","BASE",33)
    trap("Third Trap: 66% chance for Damage with Hits to be Lucky","ZhTrap3","LuckyHitsChance","BASE",66)
    trap("First Trap: 50% increased Damage","ZhTrap1","Damage","INC",50)
    trap("Second Trap: 50% increased Immobilisation Buildup","ZhTrap2","EnemyImmobilisationBuildup","INC",50)
    local magnitude={}
    for _,name in ipairs({"EnemyShockMagnitude","EnemyChillMagnitude","EnemyFreezeBuildup"}) do
        magnitude[#magnitude+1]=stat(name,"INC",50,cond("ZhTrap3"),skill("TriggeredByTrap"))
    end
    add("Third Trap: 50% increased Magnitude of Non-Damaging Ailments",unpack(magnitude))

    -- Enemy state belongs to the target. Damage taken is not a player damage increase.
    add("10% increased Critical Hit Chance against targets that are on Low Life",stat("CritChance","INC",10,enemy("LowLife")))
    add("15% more Damage against Enemies affected by Blood Boils",stat("Damage","MORE",15,enemy("ZhBloodBoils")))
    add("25% increased Critical Damage Bonus against High Alert Enemies",stat("CritMultiplier","INC",25,enemy("ZhAlert")))
    add("30% increased Damage against High Alert Enemies",stat("Damage","INC",30,enemy("ZhAlert")))
    for _,n in ipairs({20,50}) do
        add(n.."% increased damage against Demons",stat("Damage","INC",n,enemy("ZhDemon")))
    end
    for _,n in ipairs({20,30,50}) do
        add(n.."% increased damage against Undead enemies",stat("Damage","INC",n,enemy("ZhUndead")))
    end
    for _,n in ipairs({10,50}) do
        add(n.."% increased duration of Ailments on Beasts",stat("EnemyAilmentDuration","INC",n,enemy("ZhBeast")))
        add(n.."% increased Immobilisation buildup against Constructs",stat("EnemyImmobilisationBuildup","INC",n,enemy("ZhConstruct")))
    end
    add("Culling Strike against Beasts while your Companion is in your Presence",
        stat("CanCull","FLAG",true,enemy("ZhBeast"),cond("CompanionInPresence")))
    add("Hits ignore Physical Damage Reduction of Pinned Enemy Monsters",
        flagged("IgnoreEnemyPhysicalDamageReduction","FLAG",true,ModFlag.Hit,0,enemy("Pinned")))
    noCrit("Enemies Pinned by you cannot deal Critical Hits","Pinned",enemy("ZhMyPin"))
    add("Enemies Pinned by you deal 25% reduced Damage",actor("Enemy","Damage","INC",-25,"Pinned",enemy("ZhMyPin")))
    add("Enemies standing on Chilled Ground take 25% increased Fire Damage",actor("Enemy","FireDamageTaken","INC",25,"OnChilledGround"))
    add("Enemies standing on Ignited Ground take 25% increased Cold Damage",actor("Enemy","ColdDamageTaken","INC",25,"ZhIgnitedGround"))
    add("Enemies in Jagged Ground you create take 10% increased Damage",actor("Enemy","DamageTaken","INC",10,"ZhMyJaggedGround"))

    -- Grant each status once. Native rules already implement their effects.
    local function status(line,flag,key)
        add(line,actor("Enemy","Condition:"..flag,"FLAG",true,key))
    end
    status("Enemies you Fully Armour Break are Maimed","Maimed","ArmourFullyBroken")
    status("Enemies are Maimed for 4 seconds after becoming Unpinned","Maimed","ZhUnpinned4")
    status("Enemies are Intimidated for 4 seconds when you Immobilise them","Intimidated","ZhImmobilised4")
    status("Enemies you Heavy Stun while Shapeshifted are Intimidated for 6 seconds","Intimidated","ZhHeavyStun6")
    check("Gain Onslaught for 8 seconds on Killing Blow with Boosted Skills","Condition:Onslaught","FLAG",true,"ZhBoostedKill8")
    check("You have Onslaught while at maximum Satiated","Condition:Onslaught","FLAG",true,"ZhSatiated")
    check("Your Totems grant Onslaught to allies in their Presence if they have been Summoned for 4 seconds",
        "Condition:Onslaught","FLAG",true,"ZhTotem4",cond("HaveTotem"))

    -- Defences are queried without a skill configuration. Use the same global
    -- plugin gate as the outer EnemyModifier and MinionModifier entries.
    check("20% increased Stun Threshold while Parrying","StunThreshold","INC",20,"ZhParrying")
    for _,n in ipairs({25,30}) do
        check(n.."% increased Evasion Rating while Parrying","Evasion","INC",n,"ZhParrying")
    end
    noCrit("Cannot be Critically Hit while Parrying",nil,cond("ZhParrying"))
    check("25% increased Chance to Block if you've Blocked a Hit with a Blocking Skill Recently","BlockChance","INC",25,"ActiveBlockedRecently")
    check("-1 second to Energy Shield Recharge Delay when you enter Stealth",
        "EnergyShieldRechargeFaster","BASE",-1,"ZhEnterStealth")
    check("20% faster start of Energy Shield Recharge while affected by an Archon Buff","EnergyShieldRechargeFaster","INC",20,"ZhArchon")
    check("Immune to Bleeding while affected by an Archon Buff","BleedImmune","FLAG",true,"ZhArchon")
    check("Immune to Shock while affected by an Archon Buff","ShockImmune","FLAG",true,"ZhArchon")
    add("Immune to Freeze and Chill while affected by an Archon Buff",
        stat("FreezeImmune","FLAG",true,cond("ZhArchon")),stat("ChillImmune","FLAG",true,cond("ZhArchon")))
    for _,res in ipairs({"Life","Mana"}) do
        check("Regenerate 2% of maximum "..res.." per second if you have collected a Remnant Recently",res.."RegenPercent","BASE",2,"ZhRemnant")
    end
    for _,n in ipairs({3,5}) do
        check("Regenerate "..n.."% of maximum Life over 1 second when Stunned","LifeRegenPercent","BASE",n,"ZhStunRegen1")
    end
    check("You cannot be Light Stunned if you've been Stunned Recently","StunImmune","FLAG",true,"StunnedRecently")
    check("You are Unaffected by Chill while Dodge Rolling","SelfChillEffect","MORE",-100,"InDodgeRoll")
    check("+1% to Maximum Elemental Resistances while you have a Totem","ElementalResistMax","BASE",1,"HaveTotem")
    check("50% more Armour from Equipped Boots while you have a Totem","Armour","MORE",50,"HaveTotem",{type="SlotName",slotName="Boots"})
    for _,ail in ipairs({"Chill","Ignite","Shock"}) do
        check("50% reduced duration of "..(ail=="Ignite" and "Ignites" or ail).." inflicted on you while you have a Totem",
            "Self"..ail.."Duration","INC",-50,"HaveTotem")
    end
    local resists={}
    for _,element in ipairs({"Fire","Cold","Lightning"}) do
        resists[#resists+1]=stat(element.."ResistMax","BASE",2,cond("HitBy"..element.."DamageRecently"))
    end
    add("+2% to Maximum Resistances of each Elemental Damage Type you have been Hit with Recently",unpack(resists))
    check("Take -150 Physical Damage from Hits while you have Defiler","PhysicalDamageTakenWhenHit","BASE",-150,"ZhDefiler")
    check("Take 50% less Damage over Time if you've started taking Damage over Time in the past second","DamageTakenOverTime","MORE",-50,"ZhDotNew")
    check("Take 50% more Damage over Time if you haven't started taking Damage over Time in the past second","DamageTakenOverTime","MORE",50,"ZhDotOld")
    check("Defend with 120% of Armour against Projectile Attacks","ArmourDefense","MAX",20,"ZhIncomingProj")
    check("Defend with 150% of Armour against Hits from Enemies that are further than 6m away","ArmourDefense","MAX",50,"ZhIncomingFar")
    check("Defend with 200% of Armour against Critical Hits","ArmourDefense","MAX",100,"ZhIncomingCrit")

    add("50% increased Minion Damage while you have at least two different active Offerings",
        actor("Minion","Damage","INC",50,nil,cond("ZhOfferings")))
    add("Minions gain 20% increased Movement Speed if they have dealt a Critical Hit Recently",
        actor("Minion","MovementSpeed","INC",20,nil,cond("ZhMinionCrit")))
    check("Minions Revive 35% faster if all your Minions are Companions",
        "MinionRevivalSpeed","INC",35,"ZhCompanionsOnly",skill("CreatesCompanion"))
    add("Companions in your Presence have Onslaught while you are Shapeshifted",
        actor("Minion","Condition:Onslaught","FLAG",true,nil,skill("CreatesCompanion"),cond("Shapeshifted"),cond("CompanionInPresence")))
end
