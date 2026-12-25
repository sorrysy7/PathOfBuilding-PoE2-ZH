-- Run with LuaJIT from each assembled runtime, in two fresh processes.
-- Environment common to both invocations (absolute paths, disposable profile):
--   BASEDIR=<workspace>/work PARITY_XML=<fixture.xml>
--   TESTDIR=<empty temporary directory> POB2_PROFILE=$TESTDIR
--   PARITY_MODE=original  (then localized, using the same TESTDIR)
-- Optional POB2_HEADLESS_SRC points at the upstream src/ containing the two
-- headless stubs. POB2_NATIVE_PATH optionally overrides the Lua C module path.
-- For CI set PARITY_XML=:sample: to use a synthetic local fixture.
-- Persist only a fingerprint and aggregate stats. Never write or print XML.
local getenv, open, run, output = os.getenv, io.open, dofile, print
local base = getenv("BASEDIR") or "."
local wrappers = getenv("POB2_HEADLESS_SRC") or base .. "/upstream/src"
local profile = assert(getenv("TESTDIR"), "TESTDIR must be an empty temporary directory")
assert(profile ~= "" and profile == getenv("POB2_PROFILE"), "Set POB2_PROFILE to TESTDIR")
local fixture = assert(getenv("PARITY_XML"), "Set PARITY_XML to a local XML file")
local mode = getenv("PARITY_MODE")
assert(mode == "original" or mode == "localized", "Set PARITY_MODE to original or localized")
local metricsFile = profile .. "/PoB2-parity.tsv"
local stats = {
    "CombinedDPS", "TotalDPS", "TotalEHP", "PhysicalMaximumHitTaken", "FireMaximumHitTaken",
    "Life", "Mana", "Armour", "Evasion", "SpiritUnreserved",
}
local function read(path)
    local f = open(path, "rb")
    if not f then return nil end
    local bytes = f:read("*a")
    f:close()
    return bytes
end
local sample = [[<PathOfBuilding2>
    <Build targetVersion="0_1" className="Sorceress" level="60" mainSocketGroup="1" characterLevelAutoMode="false" viewMode="TREE"/>
    <Skills activeSkillSet="1">
        <SkillSet id="1">
            <Skill enabled="true" mainActiveSkill="1">
                <Gem nameSpec="Fireball" skillId="FireballPlayer" enabled="true" level="12" quality="10"/>
            </Skill>
        </SkillSet>
    </Skills>
</PathOfBuilding2>]]
local xml = fixture == ":sample:" and sample or assert(read(fixture), "Cannot read PARITY_XML")
assert(#xml > 0 and xml:find("<PathOfBuilding2", 1, true), "Invalid XML fixture")
local previous = read(metricsFile)
if mode == "original" then
    assert(previous == nil, "Use a fresh TESTDIR before generating the reference")
else
    assert(previous, "Run original in this TESTDIR first")
end
assert(not read(profile .. "/Settings.xml"), "Do not use an existing profile")

arg = {}
package.path = "./lua/?.lua;./lua/?/init.lua;./?.lua;./?/init.lua"
package.cpath = getenv("POB2_NATIVE_PATH") or (base .. "/mac/native/MacOS/?.dylib")
-- HeadlessWrapper stubs lcurl. Disable all background tasks and filesystem
-- changes during both runs, including any attempted upstream update.
os.remove, os.rename, os.execute, io.popen = nil, nil, nil, nil
local session
if getenv("POB2_TEST_PLUGINS")=="1" then
    session = profile.."/plugin-test"
    assert(session == getenv("POB2_SESSION") and mode=="localized")
    POB2_TEST_MARKERS = {}
elseif getenv("POB2_MANAGED_ENGINE")=="1" then
    session = profile.."/engine-test"
    assert(session == getenv("POB2_SESSION") and mode=="localized")
end
function os.getenv(name)
    if name=="POB2_SESSION" then return session end
    if name == "REGENERATE_MOD_CACHE" then return nil end
    return getenv(name)
end
function io.open(path, access)
    if session and (path == session.."/ready" or path == session.."/failed") then return open(path, access) end
    if access and access:find("[wa+]") then return nil, "Read-only parity test" end
    return open(path, access)
end
function print() end
function io.read() return nil end
function dofile(path)
    if path ~= "_SimpleGraphic.def.lua" then return run(path) end
    run(wrappers .. "/_SimpleGraphic.def.lua")
    function GetScriptPath() return profile end
    function GetRuntimePath() return profile end
    function GetUserPath() return profile, profile end
    function GetScreenSize() return 1600, 960 end
    function GetCursorPos() return -1, -1 end
    function DrawString() end
    function DrawStringWidth(_, _, text) return #tostring(text) * 7 end
    function ConPrintf() end
    function LaunchSubScript() return nil end
end
local function check(stage)
    assert(launch and not launch.promptMsg, "PoB error during " .. stage)
end
run(wrappers .. "/HeadlessWrapper.lua")
if session then
    for _=1,4 do runCallback("OnFrame") end
    assert(not read(session.."/failed") and read(session.."/ready")=="ready", "Plugin snapshot health check failed")
    if not POB2_TEST_MARKERS then output("PASS", "managed engine") end
end
if POB2_TEST_MARKERS then
    for _,key in ipairs({"Adapter/Main","Adapter/Catalog","Adapter/CalcFixes/Main","Adapter/GearAdvisor/Main"}) do
        assert(POB2_TEST_MARKERS[key], "Missing snapshot module " .. key)
    end
    output("PASS", "plugin snapshot")
end
check("startup")
assert((ZhCN ~= nil) == (mode == "localized"), "Unexpected runtime in " .. mode .. " mode")
if mode == "localized" and getenv("POB2_PLUGIN") then
    local client = getenv("POB2_PLUGIN")
    assert(main.controls.versionLabel.label:find("ZH "..client.."  /  PoB ",1,true), "Wrong client release")
    output("CLIENT",client)
end
assert(main.userPath == profile .. "/" or main.userPath == profile, "Profile was not isolated")
local function load(bytes)
    local ok = pcall(loadBuildFromXML, bytes, "Parity fixture")
    assert(ok, "Build import failed")
    check("import")
    runCallback("OnFrame")
    check("frame")
end
local function capture()
    local values = {}
    for _, key in ipairs(stats) do
        local value = build.calcsTab.mainOutput[key]
        assert(type(value)=="number" and math.abs(value)<math.huge, "Invalid metric " .. key)
        values[key] = value
    end
    return values
end
local function compare(reference, current, stage)
    for _, key in ipairs(stats) do
        local x, y = reference[key], current[key]
        assert(x and y and math.abs(x-y) <= 1e-8 * math.max(1, math.abs(x), math.abs(y)),
               "Parity mismatch in " .. stage .. " for " .. key)
    end
end
local tools=getenv("POB2_TEST_TOOLS")
-- Keep the native parity gate independent of the optional calculations.
-- Exercise preferences using just this single in-memory preference file.
local function switch(on,id)
    id=id or "calc-fixes"
    local ioOpen, pref = io.open
    local path = main.pluginManager.byId[id].path
    io.open=function(name, access)
        if name~=path then return ioOpen(name,access) end
        return {write=function(_,s) pref=s return true end, read=function() return pref end,
            close=function() return true end}
    end
    local ok=main.pluginManager:setEnabled(id,on)
    io.open=ioOpen
    assert(ok and main.pluginManager:enabled(id)==on,"Cannot toggle "..id)
end
if mode=="localized" then
    assert(main.pluginManager.byId["calc-fixes"].instance,"Calculation fixes failed to start")
    if main.pluginManager.byId["tree-planner"] then switch(false,"tree-planner") end
    switch(false)
elseif tools then
    local audit=run(tools.."/scan_skill_flags.lua")(data,SkillType)
    local n=audit.counts
    output("SCAN",n.skills,n.statSets,n.attackMelee,n.blankSkills,n.blankParts)
end
load(xml)
local values = capture()
for _, page in ipairs({"TREE","ITEMS","CALCS","SKILLS","IMPORT","CONFIG","NOTES","PARTY","COMPARE"}) do
    build.viewMode = page
    runCallback("OnFrame")
    check(page)
end
if ZhCN then
    assert(ZhCN.active and ZhCN.translate("Options") ~= "Options", "No Chinese translation")
    for _ = 1, 2 do
        local before = ZhCN.active
        runCallback("OnKeyDown","F7")
        runCallback("OnFrame")
        check("F7")
        assert(before ~= ZhCN.active, "Language did not switch")
        compare(values, capture(), "language switch")
    end
end
local saved = assert(build:SaveDB("parity"), "In-memory save failed")
load(saved)
compare(values, capture(), "in-memory XML roundtrip")
local version = assert(launch.versionNumber)
assert(version:match("^%d+%.%d+%.%d+"), "Missing engine version")
local header = version .. "\t" .. require("sha2").sha256(xml) .. "\n"
if tools then
    local audit=run(tools.."/scan_passives.lua")(main.tree[latestTreeVersion])
    local path=profile.."/tree-reference.tsv"
    if mode=="original" then
        local f=assert(open(path,"wb"))
        assert(f:write(audit.reference))
        assert(f:close())
    else
        local fixed=audit.compare(assert(read(path)))
        output("TREE",audit.nodes,audit.variants,audit.stats,audit.legion,fixed)
        assert(fixed>=main.zhGains.count)
    end
end
if mode == "original" then
    local f = assert(open(metricsFile, "wb"), "Cannot create parity reference")
    assert(f:write(header))
    for _, key in ipairs(stats) do assert(f:write(key, "\t", string.format("%.17g", values[key]), "\n")) end
    assert(f:close())
else
    assert(previous:sub(1,#header)==header, "Different engine version or XML fixture")
    local reference = {}
    for key, val in previous:sub(#header+1):gmatch("(%w+)\t([^\n]+)\n") do
        reference[key] = tonumber(val)
    end
    compare(reference, values, "original vs localized")
end
if mode == "localized" and tools then
    switch(true)
    runCallback("OnFrame")
    check("enable calculation fixes")
    local adjusted=capture()
    if LoadModule("ZhCN/WordRequest").mirror then
        run(tools.."/test_mirror_words.lua")(output)
    end
    run(tools.."/test_tree_input.lua")(build)
    compare(adjusted,capture(),"Chinese tree input")
    -- Independent expectation for the actor selected by this real fixture.
    -- Never substitute the player's hit when the Squire has no estimate.
    local function expectedDamage(out,base)
        if base.SquireActive then return out.SquireDPS end
        return out.CombinedDPS
    end
    run(tools.."/test_gear_preview.lua")(build, LoadModule("Adapter/GearAdvisor/Preview"),expectedDamage)
    run(tools.."/test_gear_ui.lua")(build, fixture==":sample:", tools,expectedDamage)
    local preview = LoadModule("Adapter/GearAdvisor/Preview")
    run(tools.."/test_gear_affixes.lua")(build, LoadModule("Adapter/GearAdvisor/Affixes"), preview,expectedDamage)
    run(tools.."/test_gear_rankings.lua")(preview.build(build,{}), LoadModule("Adapter/GearAdvisor/Rankings"),expectedDamage)
    run(tools.."/test_equipment.lua")(build)
    compare(adjusted, capture(), "gear advisor")
    check("plugin integration")
    switch(false)
    runCallback("OnFrame")
    compare(values, capture(), "restore native calculations")
    switch(true)
    runCallback("OnFrame")
    compare(adjusted,capture(),"re-enable calculation fixes")
    run(tools.."/test_unique_weapons.lua")(load)
    check("native weapon rankings")
    local tested=run(tools.."/test_calc_fixes.lua")(load,switch)
    output("FIXES", tested, "melee parts, toggle, manual modifiers and upstream fallback")
    local gains=run(tools.."/test_conditional_gains.lua")(load,switch)
    run(tools.."/test_passive_conditions.lua")(load,switch)
    check("conditional passive gains")
    output("GAINS", gains, "conditional passives, skill restrictions and config roundtrip")
    if main.pluginManager.byId["tree-planner"] then
        switch(true,"tree-planner")
        assert(modLib.zhTree and modLib.zhTree.enabled,"Passive planner not active")
        run(tools.."/test_bridge.lua")(load,output)
        run(tools.."/test_hidden_view.lua")(load,output)
        output("SETS",run(tools.."/test_weapon_trees.lua")(load))
        switch(false,"tree-planner")
        assert(not modLib.zhTree and not modLib.zhWeaponTrees)
        switch(true,"tree-planner")
        check("passive planner")
    end
    -- The original 1.7.0 installer predates the import controls. Exercise
    -- these in the bundled and/or snapshot pass that actually contains them.
    if build.importTab.controls.keepQuestRewards then
        run(tools.."/test_import_rewards.lua")(load,output)
        check("quest rewards on import")
    end
    if main.pluginManager.byId["import-help"] and main.pluginManager.byId["character-sync"] then
        run(tools.."/test_local_sync.lua")(load,output)
        run(tools.."/test_sync_help.lua")(load,output,switch)
        check("character sync and import guide")
    end
    if main.pluginManager.byId["equipment-craft"] then
        assert(not main.zhAnointCompatFailed)
        load(xml)
        run(tools.."/test_craft_augments.lua")(load,output)
        run(tools.."/test_craft_anoint.lua")(load,output,switch)
        run(tools.."/test_craft_panel.lua")(load,output,switch)
        if getenv("POB2_TEST_REGALIA")=="1" then
            load(sample)
            run(tools.."/test_corrupt_sockets.lua")(load,output,switch)
            run(tools.."/test_regalia_variants.lua")(load,output,switch)
            run(tools.."/test_regalia.lua")(load,output,switch)
            load(xml)
        end
        check("anointing and socketed augments")
    end
    if main.pluginManager.byId["calc-fixes"].instance.mageblood then
        load(sample)
        run(tools.."/test_mageblood.lua")(load,output,switch)
        check("Mageblood imports, variants and conditional ground")
    end
    if main.pluginManager.byId["squire-dps"] then
        load(sample)
        run(tools.."/test_squire_gear.lua")(load,output)
        run(tools.."/test_squire.lua")(load,output,switch)
        run(tools.."/test_squire_owner.lua")(load,output)
        if modLib.zhSquireStats then
            run(tools.."/test_squire_live.lua")(load,output,switch)
            run(tools.."/test_gear_squire.lua")(load,output)
            if LoadModule("Adapter/CalcFixes/SquirePlan").empty then
                run(tools.."/test_squire_combat.lua")(load,output)
                run(tools.."/test_squire_paste.lua")(load,output)
                run(tools.."/test_squire_import.lua")(load,output,switch)
                if LoadModule("Adapter/CalcFixes/SquireDamage").rageAvailable then
                    run(tools.."/test_squire_attributes.lua")(load,output)
                end
            end
        end
        check("Squire equipment, owner and rotation")
    end
    -- Only the updated snapshot declares these modules. Older installers
    -- must still pass their own regression suite before a plugin upgrade.
    for _, name in ipairs({"inputs", "engine", "actions"}) do
        if getenv("POB2_TEST_SQUIRE_"..name:upper())=="1" then
            load(sample)
            run(tools.."/test_squire_"..name..".lua")(load,output,switch,xml,profile,open,read)
            check("Squire "..name)
        end
    end
    if getenv("POB2_SQUIRE_PROFILE_1") then
        local paths={}
        for i=1,3 do paths[i]=assert(getenv("POB2_SQUIRE_PROFILE_"..i)) end
        run(tools.."/test_squire_profiles.lua")(load,output,switch,xml,profile,open,read,paths)
        check("Squire loadouts")
    end
    output("PASS", "plugin manager, item comparison, planning, unchanged build")
end
for _, key in ipairs(stats) do output(key, values[key]) end
output("PASS", mode, version, #stats .. " metrics, 9 pages, XML roundtrip")
