-- Install-mode data belongs to the Chinese edition, outside the signed bundle.
local root = assert(os.getenv("POB_MAC_USER_DIR"))
function GetUserPath()
    return root, root
end
dofile("Launch.lua")
