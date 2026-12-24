-- Reviewed strike portions in 0.26.0. The second column is the number of
-- stat sets, NOT a damage value. Unlisted parts retain their original flags.
local rules = {
    {"EvisceratePlayer", 1, "Eviscerate"},
    {"SkewerPlayer", 1, "Skewer"},
    {"ChannelledBloodiedBladePlayer", 2, "Strikes"},
    {"ChargedSlashPlayer", 3, "Base", "Readied Spin"},
    {"CyclonePlayer", 3, "Cyclone"},
    {"ArcticCyclonePlayer", 3, "Arctic Cyclone"},
    {"ViperStrikePlayer", 1, "Viper Strike"},
    {"ShadowAssaultPlayer", 1, "Strikes"},
    {"ShadowExtractionPlayer", 1, "Shadow Extraction"},
    {"BladeOfNightPlayer", 2, "Normal Strikes", "Ambushing"},
    {"EngagePlayer", 2, "Engage"},
    {"InfernalStepPlayer", 1, "Infernal Step"},
    {"ChannelledSandScourPlayer", 2, "Strike"},
    {"GladiatorsProwessPlayer", 3, "Strike"},
    {"HaemorrhagePlayer", 3, "Normal Strikes", "Final Strike"},
    {"PerforatePlayer", 4, "Strikes", "Drill"},
    {"VipersBitePlayer", 2, "Strike"},
    {"WorldcutterPlayer", 3, "Strike"},
    {"Melee1HSwordPlayer", 4, "Strike"},
    {"Melee2HSwordPlayer", 4, "Strike"},
    {"MeleeSwordSwordPlayer", 4, "Strike"},
    {"MeleeSwordShieldPlayer", 4, "Strike"},
    {"MeleeDaggerPlayer", 1, "Dagger Stab"},
    {"MeleeDaggerDaggerPlayer", 1, "Dagger Stab"},
}
local Rules = {list=rules}
local function blank(set)
    return set and type(set.baseFlags)=="table" and next(set.baseFlags)==nil
end

-- Probe the original constructor in both layouts. An upstream fallback can
-- restore melee at run time even if the exported data is still empty.
function Rules.missing(create, gem, rule, index)
    if not gem or gem.id~=rule[1] or not gem.statSets or #gem.statSets~=rule[2] then return false end
    local types=gem.skillTypes or {}
    if not (types[SkillType.Attack] and types[SkillType.Melee] and types[SkillType.Hit]
            and types[SkillType.Strike]) then return false end
    local set=gem.statSets[index]
    if not blank(set) or set.label~=rule[index+2] then return false end
    local avoid={attack_is_not_melee_override=true, base_is_projectile=true}
    for _,stat in ipairs(set.stats or {}) do
        if avoid[stat] then return false end
    end
    for _,stat in ipairs(set.constantStats or {}) do
        if avoid[stat[1]] and stat[2]~=0 then return false end
    end
    for _,mode in ipairs({"MAIN","CALCS","CALCULATOR"}) do
        local effect={grantedEffect=gem, statSet={index=index}, statSetCalcs={index=index}}
        local ok=pcall(create,effect,{},{mode=mode},{})
        local part=mode=="CALCS" and effect.statSetCalcs or effect.statSet
        local f=part.skillFlags
        if not ok or not f or not f.attack or not f.hit or f.melee~=nil or f.projectile or f.nonWeaponAttack then return false end
    end
    return true
end

-- A previously suggested manual workaround must not be counted alongside
-- the fix. Respect only enabled groups in THIS build, including comparisons.
function Rules.manual(build)
    local tab=build and build.configTab
    local cfg=tab and tab.configSets and tab.configSets[tab.activeConfigSetId]
    if not cfg then return false end
    local function matches(text)
        for line in text:lower():gmatch("[^\r\n]+") do
            line=line:gsub("^%s+",""):gsub("%s+$",""):gsub("%s+"," ")
            if line=="eviscerate deals 38% increased damage" or
               line=="eviscerate deals 18% increased damage" or
               line=="eviscerate deals 40% increased damage against heavy stunned enemies" then return true end
        end
        return false
    end
    local any=false
    for _,block in ipairs(cfg.customModsList or {}) do
        if block.text and #block.text>0 then
            any=true
            if block.enabled~=false and matches(block.text) then return true end
        end
    end
    return not any and cfg.input and cfg.input.customMods and matches(cfg.input.customMods) or false
end

-- The per-call flags are owned by this active effect, never by data.skills.
function Rules.apply(targets, effect, env)
    local gem=effect.grantedEffect
    local parts=targets[gem.id]
    if not parts then return end
    local part=env.mode=="CALCS" and effect.statSetCalcs or effect.statSet
    local set=part and parts[part.index]
    if not set or part.statSet~=set or not blank(set) then return end
    local f=part.skillFlags
    if not f or f.melee~=nil or f.projectile or not f.attack or not f.hit or f.nonWeaponAttack then return end
    if gem.id=="EvisceratePlayer" and Rules.manual(env.build) then return end
    f.melee=true
end
return Rules
