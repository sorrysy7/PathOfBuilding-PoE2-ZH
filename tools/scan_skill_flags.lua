-- Read-only audit. Use the unmodified engine's data after loading a fixture:
-- In check_parity.lua: local report = run(tools.."/scan_skill_flags.lua")(data, SkillType, output)
-- A skill tag does not prove every part should deal that type of damage.
-- Report non-melee parts independently; never use this scan as a patch list.
return function(data, types, emit)
    local function indicators(set)
        local out={}
        local function inspect(item)
            if item=="attack_is_not_melee_override" or item=="attack_is_melee_override"
                    or item=="base_is_projectile" or item=="is_area_damage" then out[item]=true end
        end
        for _,stat in ipairs(set.stats or {}) do inspect(stat) end
        for _,stat in ipairs(set.constantStats or {}) do
            if type(stat)=="table" and stat[2]~=0 then inspect(stat[1]) end
        end
        local keys={}
        for key in pairs(out) do keys[#keys+1]=key end
        table.sort(keys)
        return table.concat(keys,","),out
    end
    local counts={
        skills=0, statSets=0, attackMelee=0, missingParts=0, missingSkills=0,
        blankParts=0, blankSkills=0, singleBlankSkills=0, gemBlankSkills=0,
        gemSingleBlankSkills=0, gemBlankParts=0,
        blankExplicitNonMelee=0, blankExplicitMelee=0, blankProjectile=0, blankArea=0,
    }
    local rows,ids={},{}
    for id in pairs(data.skills) do ids[#ids+1]=id end
    table.sort(ids)
    for _,id in ipairs(ids) do
        local skill=data.skills[id]
        local sets=skill.statSets or {}
        local tags=skill.skillTypes or {}
        local primary=not skill.support and data.gemForSkill[skill]~=nil
        local melee=tags[types.Attack] and tags[types.Melee]
        counts.skills=counts.skills+1
        if melee then counts.attackMelee=counts.attackMelee+1 end
        local missing,blank=false,false
        for index,set in ipairs(sets) do
            counts.statSets=counts.statSets+1
            local flags=set.baseFlags or {}
            if melee and not flags.melee then
                missing=true
                counts.missingParts=counts.missingParts+1
                local empty=not next(flags)
                local markers,found=indicators(set)
                if empty then
                    if found.attack_is_not_melee_override then counts.blankExplicitNonMelee=counts.blankExplicitNonMelee+1 end
                    if found.attack_is_melee_override then counts.blankExplicitMelee=counts.blankExplicitMelee+1 end
                    if found.base_is_projectile then counts.blankProjectile=counts.blankProjectile+1 end
                    if found.is_area_damage then counts.blankArea=counts.blankArea+1 end
                    blank=true
                    counts.blankParts=counts.blankParts+1
                    if primary then counts.gemBlankParts=counts.gemBlankParts+1 end
                end
                local labels={}
                for _,tag in ipairs({"Hit","Strike","Slam","Area","Projectile","NonWeaponAttack","Triggered","UsedByProxy"}) do
                    if tags[types[tag]] then labels[#labels+1]=tag end
                end
                rows[#rows+1]={id=id, index=index, parts=#sets, label=set.label or "",
                    primary=primary, empty=empty, markers=markers, tags=table.concat(labels,",")}
            end
        end
        if missing then counts.missingSkills=counts.missingSkills+1 end
        if blank then
            counts.blankSkills=counts.blankSkills+1
            if #sets==1 then counts.singleBlankSkills=counts.singleBlankSkills+1 end
            if primary then
                counts.gemBlankSkills=counts.gemBlankSkills+1
                if #sets==1 then counts.gemSingleBlankSkills=counts.gemSingleBlankSkills+1 end
            end
        end
    end
    if emit then
        emit("id","index","parts","part","origin","flags","tags","partStats")
        for _,r in ipairs(rows) do
            emit(r.id,r.index,r.parts,r.label,r.primary and "primary" or "other",
                r.empty and "empty" or "nonempty",r.tags,r.markers)
        end
    end
    return {counts=counts, rows=rows}
end
