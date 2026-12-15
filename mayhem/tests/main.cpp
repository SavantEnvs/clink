// Linux runner for clink's clatch unit tests (stands in for clink/test/src/main.cpp, which sets up
// the Windows console, Lua and readline). Supplies the three os:: functions clatch::run() calls and
// the assertion globals from clink's callstack.cpp, then runs every registered test (or those whose
// name starts with argv[1]) and exits non-zero on any failure.
#include "pch.h"
#include <core/os.h>
#include <core/path.h>
#include <time.h>
#include <unistd.h>

bool g_use_gui_assertions = false;
long get_num_assertions() { return 0; }  // a failed assert() aborts the process on Linux
void (*g_assertion_hook)() = nullptr;

// str_compare.h's path-aware compare calls path::is_separator(), defined in core/src/path.cpp,
// which needs the Shell API and is not built here; this is upstream's PLATFORM_WINDOWS branch.
bool path::is_separator(int32 c) { return c == '/' || c == '\\'; }

namespace os {
bool get_temp_dir(str_base& out)
{
    const char* t = getenv("TMPDIR");
    out = (t && *t) ? t : "/tmp";
    return true;
}
bool set_current_dir(const char* dir) { return chdir(dir) == 0; }
double clock()
{
    timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return double(ts.tv_sec) + double(ts.tv_nsec) / 1e9;
}
}

int main(int argc, char** argv)
{
    return clatch::run(argc > 1 ? argv[1] : "") ? 0 : 1;
}
