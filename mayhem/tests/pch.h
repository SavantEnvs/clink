// Linux stand-in for clink/test/src/pch.h, used only to build upstream's portable clatch unit
// tests (clink/core/test, clink/terminal/test/ecma48.cpp) for mayhem/test.sh. Upstream's pch.h is
// the same three includes; the extra Win32 types below are what core/os.h (pulled in by clatch.h)
// names in declarations the tests never call.
#pragma once
#include <Windows.h>
#include <core/bldopts.h>
#include <core/base.h>
typedef long HRESULT;
typedef void* HWND;
typedef struct { DWORD dwLowDateTime, dwHighDateTime; } FILETIME;
// core/callstack.h declares these only under _MSC_VER; clatch.h uses them. Defined in main.cpp.
extern bool g_use_gui_assertions;
extern long get_num_assertions();
extern void (*g_assertion_hook)();
#include "clatch.h"
