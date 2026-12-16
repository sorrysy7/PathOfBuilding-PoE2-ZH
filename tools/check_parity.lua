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
function os.getenv(name)
    if name == "POB2_SESSION" or name == "REGENERATE_MOD_CACHE" then return nil end
    return getenv(name)
end
function io.open(path, access)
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
check("startup")
assert((ZhCN ~= nil) == (mode == "localized"), "Unexpected runtime in " .. mode .. " mode")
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
local tools = getenv("POB2_TEST_TOOLS")
if mode == "localized" and tools then
    run(tools.."/test_gear_preview.lua")(build, LoadModule("Adapter/GearAdvisor/Preview"))
    run(tools.."/test_gear_ui.lua")(build, fixture==":sample:", tools)
    local preview = LoadModule("Adapter/GearAdvisor/Preview")
    run(tools.."/test_gear_affixes.lua")(build, LoadModule("Adapter/GearAdvisor/Affixes"), preview)
    run(tools.."/test_gear_rankings.lua")(preview.build(build,{}), LoadModule("Adapter/GearAdvisor/Rankings"))
    run(tools.."/test_equipment.lua")(build)
    compare(values, capture(), "gear advisor")
    check("plugin integration")
    output("PASS", "plugin manager, item comparison, planning, unchanged build")
end
for _, key in ipairs(stats) do output(key, values[key]) end
output("PASS", mode, version, #stats .. " metrics, 9 pages, XML roundtrip")
