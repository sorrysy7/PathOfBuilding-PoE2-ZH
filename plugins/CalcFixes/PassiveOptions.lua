-- These are independent scenario inputs, not assertions about the save.
return function(check,choice)
    check("ZhSkillConsumedFrenzy","Skill consumed a Frenzy Charge?",false,
        "Assume a Frenzy Charge was consumed on this use. Only eligible skills benefit.\nEach allocated passive applies once, regardless of charge count. Holding charges alone does not count.")
    check("ZhPowerSpent","Extra Power Charge spent by spell?",false,
        "Excludes skills already consuming Power Charges and skills unable to consume charges.")
    check("ZhStunRegen1","Stun recovery active (1s)?")
    check("ZhDetonated","Detonated by a Detonator?",false,
        "For skills that can detonate after a delay. Leave off for natural detonation.")
    check("ZhSpentHeat","Skill consumed Heat?")
    check("ZhSpentDefiler","Bone spell spent 1 Defiler?")
    check("ZhAmbush","Ambushing with this skill?",false,
        "Applies to all selected skills. Use individual skill damage for a mixed rotation.")
    check("ZhDuringEmpowered","During an Empowered Attack?",false,
        "Only for your Stun Threshold during this attack. Use the Empowered option for attack damage.")
    check("ZhDamaging8","Damaging ailment in last 8s?")
    check("ZhExtract8","Hits extracted Impale in last 8s?")
    check("ZhLowHit8","Hit on Low Life in last 8s?")
    check("ZhConsumedBleed","Consumed Bleeding recently?")
    check("ZhNextProjectile","Next projectile after melee parry?")
    check("ZhNextMelee","Next melee after projectile parry?")
    check("ZhClear3m","No enemies within 3 metres?",false,
        "Set enemy distance above 30 units. This also assumes no other enemies are nearby.")
    check("ZhEnterStealth","Just entered Stealth?",false,
        "Only the recharge delay on entering Stealth. Remaining in Stealth does not refresh it.")
    check("ZhGlory20","Used Glory skill in last 20s?")
    check("ZhNoFragments","No recent Fragment triggers?")
    check("ZhBoostedKill8","Boosted killing blow in last 8s?")
    check("ZhSatiated","At maximum Satiated?")
    check("ZhTotem4","In presence of 4s old totem?",false,
        "Also requires a summoned totem. Only models the buff on you.")
    check("ZhParrying","Currently parrying?")
    check("ZhArchon","Affected by an Archon buff?")
    check("ZhRemnant","Collected a Remnant recently?")
    check("ZhDefiler","Have Defiler?")
    check("ZhIncomingProj","Incoming projectile attack?")
    check("ZhIncomingFar","Hit from beyond 6 metres?")
    check("ZhIncomingCrit","Incoming hit is critical?",false,
        "Only selects the armour defence multiplier for this hit. Set enemy critical chance separately.")
    check("ZhOfferings","Two different Offerings active?")
    check("ZhMinionCrit","Minion crit recently?")
    check("ZhCompanionsOnly","All minions are Companions?")
    check("ZhBloodBoils","Enemy affected by Blood Boils?",true)
    check("ZhAlert","Enemy on High Alert?",true)
    check("ZhMyPin","Enemy pinned by you?",true,
        "Also check that the enemy is Pinned. Used only for effects that require your own pin.")
    check("ZhIgnitedGround","Enemy on Ignited Ground?",true)
    check("ZhMyJaggedGround","Enemy on your Jagged Ground?",true)
    check("ZhUnpinned4","Enemy unpinned in last 4s?",true)
    check("ZhImmobilised4","You immobilised enemy in last 4s?",true)
    check("ZhHeavyStun6","Heavy stun in form in last 6s?",true)
    choice("ZhTrapOrder","Trap order on leaving Stealth",false,{
        {"ZhTrap1","First trap"},
        {"ZhTrap2","Second trap"},
        {"ZhTrap3","Third trap"},
    })
    choice("ZhMonsterType","Enemy family",true,{
        {"ZhBeast","Beast"},
        {"ZhDemon","Demon"},
        {"ZhUndead","Undead"},
        {"ZhConstruct","Construct"},
    })
    choice("ZhIncomingDot","Damage over time started",false,{
        {"ZhDotNew","Last second"},
        {"ZhDotOld","Not last second"},
    })
end
