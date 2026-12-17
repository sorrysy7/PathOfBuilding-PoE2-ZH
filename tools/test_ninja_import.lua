-- From the repository root: luajit tools/test_ninja_import.lua
local ninja = dofile("plugins/CalcFixes/NinjaImport.lua")
local opened
function OpenURL(url)
    assert(not opened, "unexpected second browser request")
    opened = url
end

local root = "https://poe.ninja/poe2/"
local route = "builds/runesofaldur/character/Example-1234/Some_Name"
local profile = "profile/Example-1234/runesofaldur/character/Some_Name"
local legacy = "profile/Example-1234/character/Some_Name"
local function valid(input, expected)
    opened = nil
    assert(ninja.match(input) and ninja.parse(input) == expected, input)
    assert(not opened, "pasting a URL must not open the browser")
    assert(ninja.open(input) and opened == expected, input)
    assert(ninja.parse(opened) == expected)
end
valid(root .. route, root .. route)
valid("  HTTP://POE.NINJA/poe2/" .. route .. "/?i=3&search=name%3Dtest#i=2\n", root .. route)
valid("poe.ninja/poe2/" .. profile, root .. profile)
valid(root .. legacy .. "#i=1", root .. legacy)
valid(root .. route .. "?search=foo&timemachine=week-4#i=3", root .. route .. "?timemachine=week-4")
valid(root .. route .. "?timemachine=day-2&tracking=ignored", root .. route .. "?timemachine=day-2")
valid(root .. route .. "?timemachine=day-1%0A#i=3", root .. route)
valid(root .. "profile/名%231234/character/火", root .. "profile/%E5%90%8D%231234/character/%E7%81%AB")

opened = nil
for _, input in ipairs({
    false, 123, "", "eNrtPWlz2ziyn1e_", "https://pobb.in/example",
    root .. "pob/abc123", root .. "pob/raw/abc123", root .. "builds",
    "https://poe.ninja/poe1/" .. route, "https://poe.ninja.evil.test/poe2/" .. route,
    "https://poe.ninja@evil.test/poe2/" .. route, "https://user@poe.ninja/poe2/" .. route,
    "https://poe.ninja:443/poe2/" .. route, "file://poe.ninja/poe2/" .. route,
    "https://example.test/?url=" .. root .. route, root .. "profile/Example-1234",
    root .. "builds/runesofaldur/character/Example-1234/", root .. route .. "/redirect",
    root .. route .. "%0a", root .. route .. "\r\ninput", root .. route .. "%00",
    root .. route .. "%25", root .. route .. "%2Fpath", root .. route .. "%5cpath",
    root .. route .. "%2", root .. route .. "\\foo", root .. route .. "&other",
    root .. "profile/%2e%2e/character/Test", root .. "profile/x/character/.",
    root .. route .. string.rep("x", 9000),
}) do
    assert(not ninja.match(input) and ninja.parse(input) == nil, tostring(input))
    assert(not ninja.open(input) and not opened, tostring(input))
end
assert(not ninja.open(nil) and not opened)
print("PASS: poe.ninja character links, browser handoff and upstream share-code isolation")
