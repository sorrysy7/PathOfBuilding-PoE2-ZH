-- Exercise the real configuration model. Allocate isolated nodes without
-- pathing so each assertion measures just that node and its native siblings.
return function(load,switch)
    local function frame()
        build.buildFlag=true
        runCallback("OnFrame")
        assert(not launch.promptMsg,launch.promptMsg)
    end
    local function setup(id,helmet,...)
        local skill=assert(data.skills[id],id)
        local source=id=="FireTrapPlayer" and data.skills.FireTrapThrowPlayer or skill
        local gem=assert(data.gems[data.gemForSkill[source]],id)
        local item=helmet and ([=[<Item id="1">
Rarity: NORMAL
%s
Item Level: 80
Implicits: 0
</Item><ItemSet id="1"><Slot name="Helmet" itemId="1"/></ItemSet>]=]):format(helmet) or ""
        load(([=[<PathOfBuilding2>
  <Build targetVersion="0_1" className="Sorceress" level="80" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="CONFIG"/>
  <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true" mainActiveSkill="1">
    <Gem nameSpec="%s" skillId="%s" gemId="%s" variantId="%s" enabled="true" level="16" quality="0"/>
  </Skill></SkillSet></Skills>
  <Items activeItemSet="1">%s</Items>
</PathOfBuilding2>]=]):format(source.name,gem.grantedEffectId,gem.gameId,gem.variantId,item))
        for _,key in ipairs({...}) do
            local node=assert(build.spec.nodes[key])
            node.alloc=true
            node.allocMode=0
            build.spec.allocNodes[key]=node
        end
        frame()
        local current=build.calcsTab.mainEnv.player.mainSkill.activeEffect.grantedEffect.id
        assert(current==id,id.." vs "..current)
    end
    local function set(values)
        local t=build.configTab
        local input=t.configSets[t.activeConfigSetId].input
        for var,value in pairs(values) do
            assert(t.varControls[var],var)
            input[var]=value
        end
        t:BuildModList()
        t:UpdateControls()
        frame()
    end
    local function env() return build.calcsTab.mainEnv end
    local function sum(kind,name)
        local skill=env().player.mainSkill
        return skill.skillModList:Sum(kind,skill.skillCfg,name)
    end
    local function enemy(name) return env().enemyDB:Sum("INC",nil,name) end
    local function out() return build.calcsTab.mainOutput end
    local spell="FireballPlayer"
    -- Importing a legacy config maps Glory across all sets. The native
    -- low-life and hit switches affect more than one passive: do not infer them.
    load([=[<PathOfBuilding2>
      <Build targetVersion="0_1" className="Sorceress" level="80" viewMode="CONFIG"/>
      <Config activeConfigSet="1">
        <ConfigSet id="1">
          <Input name="conditionZhGlory20" boolean="true"/>
          <Input name="conditionZhLowHit8" boolean="true"/>
        </ConfigSet>
        <ConfigSet id="2">
          <Input name="conditionZhGlory20" boolean="true"/>
          <Input name="conditionUsedGlorySkillInPast20Sec" boolean="false"/>
        </ConfigSet>
      </Config>
    </PathOfBuilding2>]=])
    local sets=build.configTab.configSets
    assert(sets[1].input.conditionUsedGlorySkillInPast20Sec and not sets[2].input.conditionUsedGlorySkillInPast20Sec)
    assert(not sets[1].input.conditionLowLife and not sets[1].input.conditionBeenHitRecently)
    assert(main.pluginManager:open("calc-fixes"))
    assert(main.popups[1].controls.example.label:find("低血",1,true))
    main:ClosePopup()
    set({conditionUsedGlorySkillInPast20Sec=false})
    local saved=build:SaveDB("config")
    assert(not saved:find("conditionZhGlory20",1,true))
    load(saved)
    assert(not build.configTab.configSets[1].input.conditionUsedGlorySkillInPast20Sec)

    setup(spell,nil,9323,55048,18419)
    local function moreDamage()
        local skill=env().player.mainSkill
        return skill.skillModList:More(skill.skillCfg,"Damage")
    end
    local initial=moreDamage()
    local rage=sum("BASE","MaximumRage")
    local maxResist=sum("BASE","ElementalResistMax")
    set({conditionUsedGlorySkillInPast20Sec=true,conditionBeenHitRecently=true,conditionLowLife=true,conditionHaveTotem=true})
    local nativeDPS=out().TotalDPS
    local function native()
        assert(math.abs(moreDamage()/initial-1.20)<0.0001 and out().TotalDPS==nativeDPS)
        assert(sum("BASE","MaximumRage")==rage+15 and sum("BASE","ElementalResistMax")==maxResist+1)
    end
    native()
    switch(false) frame()
    native()
    switch(true) frame()
    native()
    setup(spell,nil,37967,3698,37046,48617,2967,4447)
    local base=sum("INC","Damage")
    local dps=out().TotalDPS
    assert(main.pluginManager:open("calc-fixes"))
    main.popups[1].controls.conditions:Click()
    frame()
    local controls=build.configTab.varControls
    assert(controls.conditionZhBloodBoils:IsShown() and controls.ZhMonsterType:IsShown())
    assert(not controls.conditionZhArchon:IsShown())
    set({conditionZhBloodBoils=true})
    assert(math.abs(out().TotalDPS/dps-1.15)<0.001)
    set({conditionZhBloodBoils=false,ZhMonsterType="ZhDemon"})
    assert(sum("INC","Damage")==base+50)
    set({ZhMonsterType="ZhUndead"})
    assert(sum("INC","Damage")==base+50)
    set({ZhMonsterType="ZhBeast"})
    assert(sum("INC","Damage")==base and sum("INC","EnemyAilmentDuration")==50)
    set({ZhMonsterType="NONE",conditionZhIgnitedGround=true,conditionZhMyJaggedGround=true,
         conditionEnemyOnChilledGround=true,conditionZhMyPin=true})
    assert(enemy("Damage")==0 and not env().enemyDB:Flag(nil,"NeverCrit"))
    assert(enemy("ColdDamageTaken")==25 and enemy("FireDamageTaken")==25 and enemy("DamageTaken")==10)
    set({conditionEnemyPinned=true})
    assert(enemy("Damage")==-25 and env().enemyDB:Flag(nil,"NeverCrit"))
    switch(false) frame()
    assert(enemy("Damage")==0 and enemy("ColdDamageTaken")==0 and enemy("DamageTaken")==0)
    switch(true) frame()
    assert(enemy("Damage")==-25 and enemy("ColdDamageTaken")==25)

    setup(spell,nil,34497,18419,59781,10612,15991,63739,46124)
    local cap=env().modDB:Sum("BASE",nil,"FireResistMax","ElementalResistMax")
    local dot=out().PhysicalTakenDotMult
    set({ZhIncomingDot="ZhDotNew",conditionHaveTotem=true,conditionZhArchon=true,conditionZhRemnant=true})
    assert(out().PhysicalTakenDotMult==dot*0.5 and env().modDB:Sum("BASE",nil,"FireResistMax","ElementalResistMax")==cap+1)
    for _,ail in ipairs({"Bleed","Freeze","Chill","Shock"}) do assert(env().modDB:Flag(nil,ail.."Immune"),ail) end
    assert(env().modDB:Sum("BASE",nil,"LifeRegenPercent")==3) -- one native, two conditional
    set({ZhIncomingDot="ZhDotOld",conditionZhArchon=false})
    assert(out().PhysicalTakenDotMult==dot*1.5 and not env().modDB:Flag(nil,"FreezeImmune"))
    set({ZhIncomingDot="NONE",conditionHaveTotem=false})
    assert(out().PhysicalTakenDotMult==dot and env().modDB:Sum("BASE",nil,"FireResistMax","ElementalResistMax")==cap)
    for _,helmet in ipairs({"Rusted Greathelm","Shabby Hood",false}) do
        setup(spell,helmet,2843)
        assert(not not env().modDB:Flag(nil,"BleedImmune")==(helmet=="Rusted Greathelm"),tostring(helmet))
        assert(not not env().modDB:Flag(nil,"PoisonImmune")==(helmet=="Shabby Hood"),tostring(helmet))
        switch(false) frame()
        assert(not env().modDB:Flag(nil,"BleedImmune","PoisonImmune"))
        switch(true) frame()
    end
    setup(spell,nil,43250)
    local function maximum(element) return env().modDB:Sum("BASE",nil,element.."ResistMax") end
    local fire,cold,lightning=maximum("Fire"),maximum("Cold"),maximum("Lightning")
    set({conditionHitByFireDamageRecently=true})
    assert(maximum("Fire")==fire+2 and maximum("Cold")==cold and maximum("Lightning")==lightning)
    switch(false) frame()
    assert(maximum("Fire")==fire)
    switch(true) frame()
    assert(maximum("Fire")==fire+2)
    -- Teachings of the Brotherhood is locked until Oath of Brotherhood is taken.
    setup(spell,"Twig Circlet",20677,10451,17553,19573,38479,2843)
    local delay=out().EnergyShieldRechargeDelay
    assert(not env().modDB:Flag(nil,"BleedImmune","PoisonImmune"))
    set({conditionInStealth=true,enemyDistance=31})
    assert(out().EnergyShieldRechargeDelay==delay and sum("BASE","PierceChance")==0)
    set({conditionZhEnterStealth=true,enemyDistance=30})
    assert(out().EnergyShieldRechargeDelay==delay-1 and sum("BASE","PierceChance")==100)
    -- Same location, different class. Saved conditions must not leak between variants.
    setup(spell,nil,36479)
    build.configTab.controls.search:SetText("条件天赋",true)
    frame()
    local point=build.spec.nodes[36479]
    local original=build.spec.tree.nodes[36479]
    assert(not build.configTab.varControls.conditionZhExtract8:IsShown())
    build.spec:ReplaceNode(point,original.options.Shadow)
    frame()
    assert(build.configTab.varControls.conditionZhExtract8:IsShown())
    local shadow=sum("INC","Damage")
    set({conditionZhExtract8=true,conditionZhDamaging8=true})
    assert(sum("INC","Damage")==shadow+32)
    build.spec:ReplaceNode(point,original)
    frame()
    assert(not build.configTab.varControls.conditionZhExtract8:IsShown())
    local normal=sum("INC","Damage")
    set({conditionZhExtract8=false,conditionZhDamaging8=false})
    assert(sum("INC","Damage")==normal)

    setup(spell,nil,64326,2516,26563,9609,47994)
    local crit=sum("INC","CritChance")
    local total=out().TotalDPS
    set({conditionZhSpentHeat=true,conditionZhSpentDefiler=true,conditionZhPowerSpent=true,ZhTrapOrder="ZhTrap1"})
    assert(sum("BASE","DamageGainAsFire")==0 and sum("BASE","LuckyHitsChance")==0)
    assert(crit==sum("INC","CritChance") and math.abs(out().TotalDPS/total-1.4)<0.001)
    setup("BoneCagePlayer",nil,26563)
    crit=sum("INC","CritChance")
    set({conditionZhSpentDefiler=true})
    assert(crit+30==sum("INC","CritChance"))
    setup("ExplosiveGrenadePlayer",nil,64326)
    set({conditionZhSpentHeat=true})
    assert(sum("BASE","DamageGainAsFire")==15)
    setup("FireTrapPlayer",nil,9609,47994)
    for i,chance in ipairs({11,33,66}) do
        set({ZhTrapOrder="ZhTrap"..i})
        assert(sum("BASE","LuckyHitsChance")==chance)
    end
    setup("SummonAzmerianWolfPlayer",nil,31129,5777,27009)
    local function minions(name) return env().player.mainSkill.minion.modDB:Sum("INC",nil,name) end
    local move,damage=minions("MovementSpeed"),minions("Damage")
    set({conditionZhCompanionsOnly=true,conditionZhMinionCrit=true,conditionZhOfferings=true})
    assert(sum("INC","MinionRevivalSpeed")==35)
    assert(minions("MovementSpeed")==move+20 and minions("Damage")==damage+50)
end
