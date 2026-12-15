// Minimal Win32 stand-in so clink's portable parsing cores (core/str*, terminal/ecma48_iter)
// compile on Linux for fuzzing. Only types/aliases those files actually use are declared.
#pragma once
#include <wchar.h>
#include <wctype.h>
#include <string.h>
#include <strings.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#define stricmp strcasecmp
#define strnicmp strncasecmp
#define _stricmp strcasecmp
#define _strnicmp strncasecmp
#define wcsicmp wcscasecmp
#define _wcsicmp wcscasecmp
#ifdef CLINK_STUB_UNIT_TESTS
// str.h's format() formats with a va_list, then formats again with the same one. On Windows a
// va_list is a plain pointer passed by value, so that works; on x86-64 Linux the first call
// consumes it. These wrappers format from a copy, which is what the Windows ABI gives.
static inline int clink_vsnprintf(char* d, size_t n, const char* f, va_list a)
{
    va_list c; va_copy(c, a); int r = vsnprintf(d, n, f, c); va_end(c); return r;
}
// MSVC's _vsnwprintf returns -1 when the output does not fit in n but still writes the first n
// characters (no NUL; exactly n returns n, also without a NUL); with (NULL, 0) it returns the length needed. glibc's vswprintf returns -1
// in both cases, so format in full into a scratch buffer and copy.
static inline int clink_vsnwprintf(wchar_t* d, size_t n, const wchar_t* f, va_list a)
{
    va_list c;
    for (size_t cap = 256; cap <= (1u << 24); cap *= 2)
    {
        wchar_t* tmp = (wchar_t*)malloc(cap * sizeof(wchar_t));
        if (!tmp) return -1;
        va_copy(c, a); int r = vswprintf(tmp, cap, f, c); va_end(c);
        if (r < 0) { free(tmp); continue; }
        if (d && n)
        {
            if ((size_t)r < n) wmemcpy(d, tmp, (size_t)r + 1);
            else if ((size_t)r == n) wmemcpy(d, tmp, n);  // fits exactly: no NUL, returns n
            else { wmemcpy(d, tmp, n); r = -1; }
        }
        free(tmp);
        return r;
    }
    return -1;
}
#define vsnprintf clink_vsnprintf
#define _vsnwprintf clink_vsnwprintf
#else
#define _vsnwprintf vswprintf
#endif
#define _vsnprintf vsnprintf
typedef unsigned long DWORD;
typedef unsigned char BYTE;
typedef unsigned short WORD;
typedef int BOOL;
typedef void* HANDLE;
typedef wchar_t WCHAR;
#ifdef CLINK_STUB_UNIT_TESTS
// Unit-test build only (mayhem/tests): match the Win32/MSVC behavior upstream's clatch tests
// assert on. ecma48's "osc envvar" test reads a real variable through OSC 9;8, so follow the
// Win32 contract over getenv(): too small a buffer returns the size needed including the NUL,
// otherwise the copied length without it; 0 when unset.
static inline DWORD GetEnvironmentVariableW(const wchar_t* name, wchar_t* buf, DWORD size)
{
    char n[1024];
    size_t nl = wcstombs(n, name, sizeof(n));
    if (nl == (size_t)-1 || nl >= sizeof(n)) return 0;
    const char* v = getenv(n);
    if (!v) return 0;
    size_t len = mbstowcs(NULL, v, 0);
    if (len == (size_t)-1) return 0;
    if (!buf || size <= len) return (DWORD)(len + 1);
    mbstowcs(buf, v, len + 1);
    return (DWORD)len;
}
#else
// ecma48_iter.cpp's OSC 9;8 "get envvar" reads the process environment; report "not set".
static inline DWORD GetEnvironmentVariableW(const wchar_t*, wchar_t*, DWORD) { return 0; }
#endif
#include <stdint.h>
typedef wchar_t* LPWSTR;
// CharLowerW with a code point in the low word lower-cases that single character (Win32 contract).
static inline wchar_t* CharLowerW(wchar_t* p)
{
    uintptr_t c = (uintptr_t)p;
    if (c <= 0xffff)
        return (wchar_t*)(uintptr_t)towlower((wint_t)c);
    for (wchar_t* q = p; *q; ++q)
        *q = (wchar_t)towlower((wint_t)*q);
    return p;
}
#ifdef __cplusplus
// winnt.h's bitwise operators for flag enums.
#define DEFINE_ENUM_FLAG_OPERATORS(T) \
    inline constexpr T operator|(T a, T b) { return T(((int)a) | ((int)b)); } \
    inline constexpr T operator&(T a, T b) { return T(((int)a) & ((int)b)); } \
    inline constexpr T operator^(T a, T b) { return T(((int)a) ^ ((int)b)); } \
    inline constexpr T operator~(T a) { return T(~((int)a)); } \
    inline T& operator|=(T& a, T b) { return a = a | b; } \
    inline T& operator&=(T& a, T b) { return a = a & b; }
#endif
// clink's terminal/wcwidth.h declares a global function pointer named `wcwidth`, which collides
// with POSIX wcwidth() from <wchar.h> (already included above); rename clink's.
#define wcwidth clink_wcwidth_fnptr
