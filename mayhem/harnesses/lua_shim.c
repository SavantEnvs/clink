// Link-time stand-ins for the clink Lua host pieces that live in files not built here
// (lua.c's lua_fwrite, liolib.c's g_clink_callbacks): script output is discarded.
#include <stdio.h>
#include <strings.h>
#include "lua.h"
#include "luaconf.h"
size_t lua_fwrite(const void* b, size_t s, size_t c, FILE* f) { (void)b; (void)s; (void)f; return c; }
const lua_clink_callbacks* g_clink_callbacks = 0;
