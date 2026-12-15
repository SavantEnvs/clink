// Stand-in for clink_wcswidth() from clink/terminal/src/wcwidth.cpp, which is not built here:
// that file queries the Windows version (OSVERSIONINFO) and console font at run time and so does
// not compile without Win32. This counts one cell per code point, decoding with clink's own
// str_iter, so ecma48_iter's cell counting still runs over every decoded character.
#include <Windows.h>
#include <core/base.h>
#include <core/str_iter.h>

extern "C" uint32 clink_wcswidth(const char* s, uint32 len)
{
    uint32 cells = 0;
    str_iter it(s, int32(len));
    while (it.more())
    {
        it.next();
        ++cells;
    }
    return cells;
}

// Stand-in for set_console_title() (clink/terminal, SetConsoleTitleW): there is no console here,
// so the OSC 0/2 "set title" that ecma48_processor() forwards is dropped.
void set_console_title(const char* title)
{
    (void)title;
}
