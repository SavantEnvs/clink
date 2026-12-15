// Fuzz the bundled wildmatch globber (wildmatch/wildmatch/wildmatch.c), clink's glob matcher.
// Input: <flags byte><pattern> NUL <string>. Without a NUL the remainder is the pattern and the
// string is empty.
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <wildmatch/wildmatch.h>

int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size < 1)
        return -1;
    int flags = data[0] & (WM_NOESCAPE | WM_PATHNAME | WM_PERIOD | WM_LEADING_DIR | WM_CASEFOLD |
                          WM_WILDSTAR | WM_SLASHFOLD);
    data++; size--;
    char* buf = (char*)malloc(size + 2);
    memcpy(buf, data, size);
    buf[size] = '\0';
    buf[size + 1] = '\0';
    const char* pattern = buf;
    size_t plen = strlen(buf);
    const char* string = (plen < size) ? buf + plen + 1 : buf + size;
    wildmatch(pattern, string, flags);
    free(buf);
    return 0;
}
