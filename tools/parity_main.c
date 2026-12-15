/* Minimal headless LuaJIT harness linked to the same library as the Mac app. */
#include <stdio.h>
typedef struct lua_State lua_State;
extern lua_State *luaL_newstate(void);
extern void luaL_openlibs(lua_State *);
extern int luaL_loadfile(lua_State *, const char *);
extern int lua_pcall(lua_State *, int, int, int);
extern const char *lua_tolstring(lua_State *, int, size_t *);
extern void lua_close(lua_State *);

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    lua_State *state = luaL_newstate();
    if (!state) return 2;
    luaL_openlibs(state);
    int failed = luaL_loadfile(state, argv[1]) || lua_pcall(state, 0, 0, 0);
    if (failed) {
        const char *error = lua_tolstring(state, -1, NULL);
        fprintf(stderr, "%s\n", error ? error : "LuaJIT parity test failed");
    }
    lua_close(state);
    return failed;
}
