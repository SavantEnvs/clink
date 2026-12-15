// Fuzz clink's UTF-8/UTF-16 string decoding and tokenising (clink/core):
//   str_iter<char>::next()  — UTF-8 decoder (upstream fix ed692e67ea: overread on invalid UTF-8)
//   to_utf16 / to_utf8      — str_convert.cpp round trip
//   str_tokeniser           — word splitting with quote pairs, as used for command lines
// The input is copied to an exact-size heap buffer with an explicit length, so ASan sees any
// read past the end of the bytes the caller handed in.
#include <Windows.h>
#include <core/base.h>
#include <core/str.h>
#include <core/str_iter.h>
#include <core/str_tokeniser.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size > (1u << 20))
        return -1;  // str_iter takes an int32 length
    char* buf = (char*)malloc(size ? size : 1);
    memcpy(buf, data, size);
    const int32 n = (int32)size;

    {
        str_iter it(buf, n);
        while (it.more())
            it.next();
    }
    {
        wstr<> w;
        str_iter it(buf, n);
        to_utf16(w, it);
        str<> back;
        to_utf8(back, w.c_str());
        wstr_iter wit(w.c_str(), w.length());
        while (wit.more())
            wit.next();
    }
    {
        str_tokeniser t(str_iter(buf, n), " ;&|\t");
        t.add_quote_pair("\"");
        t.add_quote_pair("()");
        str_iter tok;
        while (t.next(tok)) {}
    }

    free(buf);
    return 0;
}
