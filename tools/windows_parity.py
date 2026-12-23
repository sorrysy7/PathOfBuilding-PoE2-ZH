"""Run a single headless parity script with the installed Windows x64 LuaJIT."""
import ctypes as c
import os
from pathlib import Path
import sys


def main():
    native = Path(sys.argv[1]).resolve()
    # Use exactly the DLLs staged from the checked portable archive. Each
    # process owns one Lua state, just like the Mac parity_main.c runner.
    with os.add_dll_directory(str(native)):
        lua = c.CDLL(str(native / "lua51.dll"))
        state = c.c_void_p
        lua.luaL_newstate.restype = state
        lua.luaL_openlibs.argtypes = [state]
        lua.luaL_openlibs.restype = None
        lua.luaL_loadfile.argtypes = [state, c.c_char_p]
        lua.lua_pcall.argtypes = [state, c.c_int, c.c_int, c.c_int]
        lua.lua_tolstring.argtypes = [state, c.c_int, c.c_void_p]
        lua.lua_tolstring.restype = c.c_char_p
        lua.lua_close.argtypes = [state]
        lua.lua_close.restype = None
        vm = lua.luaL_newstate()
        if not vm:
            raise MemoryError("LuaJIT initialization failed")
        try:
            lua.luaL_openlibs(vm)
            script = Path(sys.argv[2]).resolve().as_posix().encode("mbcs")
            if lua.luaL_loadfile(vm, script) or lua.lua_pcall(vm, 0, 0, 0):
                msg = lua.lua_tolstring(vm, -1, None) or b"LuaJIT parity test failed"
                raise RuntimeError(msg.decode("utf-8", "replace"))
        finally:
            lua.lua_close(vm)


if __name__ == "__main__":
    main()
