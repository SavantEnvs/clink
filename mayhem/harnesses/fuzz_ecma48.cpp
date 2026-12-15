// Fuzz clink's ECMA-48 / ANSI escape-sequence parser (clink/terminal/src/ecma48_iter.cpp),
// which clink runs over text that programs and prompt scripts write to the terminal:
// C0/C1 controls, CSI parameters, OSC/DCS command strings, plus cell_count() width measurement.
#include <Windows.h>
#include <core/base.h>
#include <core/str.h>
#include <terminal/ecma48_iter.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

uint32 cell_count(const char* in, int32 len, int32* end_offset);

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size > (1u << 20))
        return -1;  // ecma48_iter takes an int32 length
    char* buf = (char*)malloc(size ? size : 1);
    memcpy(buf, data, size);
    const int32 n = (int32)size;

    ecma48_state state;
    ecma48_iter iter(buf, state, n);
    while (const ecma48_code& code = iter.next())
    {
        switch (code.get_type())
        {
        case ecma48_code::type_c1:
            if (code.get_code() == ecma48_code::c1_csi)
            {
                ecma48_code::csi<32> csi;
                if (code.decode_csi(csi))
                    for (int32 i = 0; i < csi.param_count; ++i)
                        (void)csi.get_param(i);
            }
            else if (code.get_code() == ecma48_code::c1_osc)
            {
                ecma48_code::osc osc;
                code.decode_osc(osc);
            }
            else
            {
                str<> s;
                code.get_c1_str(s);
            }
            break;
        default:
            break;
        }
    }

    int32 end = 0;
    cell_count(buf, n, &end);

    free(buf);
    return 0;
}
