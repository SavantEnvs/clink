// Fuzz clink's bundled Lua 5.2 interpreter (lua/src) with a script, the way clink runs Lua
// scripts: lexer, parser, code generator, VM, and the base/string/table/math/coroutine/bit32/
// debug libraries. debug.getlocal with a vararg index reaches CVE-2020-24370 (upstream fix
// 5917c78752).
//
// Text chunks only ("t"), also for the script's own load(): Lua 5.2's binary-chunk loader does no
// verification by design, so malformed bytecode crashing the VM is documented behaviour, not a
// defect. The wrapper keeps load()'s "env given" vs "env absent" distinction (lbaselib.c).
//
// Per-input state: a fresh lua_State per input. Resource bounds are deterministic, not timers:
// an allocator that refuses to grow past 64 MiB (Lua turns that into a catchable memory error),
// and a count hook that raises a Lua error after 10M VM instructions. debug.sethook is removed
// from the debug table so a script cannot uninstall the instruction bound.
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"

#define MEM_LIMIT (64u << 20)
#define STEP_LIMIT 10000000L

typedef struct { size_t used; } fuzz_ud;  // bytes currently allocated (64 MiB cap)

static void* limited_alloc(void* ud, void* ptr, size_t osize, size_t nsize)
{
    fuzz_ud* u = (fuzz_ud*)ud;
    if (ptr == NULL)
        osize = 0;
    if (nsize == 0) {
        free(ptr);
        u->used -= osize;
        return NULL;
    }
    if (nsize > osize && u->used + (nsize - osize) > MEM_LIMIT)
        return NULL;
    void* p = realloc(ptr, nsize);
    if (p)
        u->used = u->used - osize + nsize;
    return p;
}

static void step_hook(lua_State* L, lua_Debug* ar)
{
    (void)ar;
    luaL_error(L, "instruction limit");
}

static int on_panic(lua_State* L)
{
    (void)L;
    abort();
}

int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    fuzz_ud ud = { 0 };
    lua_State* L = lua_newstate(limited_alloc, &ud);
    if (!L)
        return 0;
    lua_atpanic(L, on_panic);
    luaL_requiref(L, "_G", luaopen_base, 1);
    luaL_requiref(L, LUA_COLIBNAME, luaopen_coroutine, 1);
    luaL_requiref(L, LUA_TABLIBNAME, luaopen_table, 1);
    luaL_requiref(L, LUA_STRLIBNAME, luaopen_string, 1);
    luaL_requiref(L, LUA_BITLIBNAME, luaopen_bit32, 1);
    luaL_requiref(L, LUA_MATHLIBNAME, luaopen_math, 1);
    luaL_requiref(L, LUA_DBLIBNAME, luaopen_debug, 1);
    lua_pushnil(L);
    lua_setfield(L, -2, "sethook");
    lua_settop(L, 0);
    // dofile/loadfile would read the filesystem; keep each input self-contained.
    lua_pushnil(L); lua_setglobal(L, "dofile");
    lua_pushnil(L); lua_setglobal(L, "loadfile");
    if (luaL_dostring(L,
            "local l = load\n"
            "load = function(...)\n"
            "  local c, n, _, e = ...\n"
            "  if select('#', ...) >= 4 then return l(c, n, 't', e) end\n"
            "  return l(c, n, 't')\n"
            "end\n") != LUA_OK)
        abort();
    lua_settop(L, 0);
    lua_sethook(L, step_hook, LUA_MASKCOUNT, STEP_LIMIT);

    if (luaL_loadbufferx(L, (const char*)data, size, "=fuzz", "t") == LUA_OK)
        lua_pcall(L, 0, 0, 0);
    lua_close(L);
    return 0;
}
