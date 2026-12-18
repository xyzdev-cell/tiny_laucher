#include "command_line.h"
#include <wchar.h>

#define TF_COMMAND_LIMIT 32767u

static BOOL append(wchar_t *buffer, size_t *length, wchar_t ch) {
    if (*length >= TF_COMMAND_LIMIT - 1) return FALSE;
    buffer[(*length)++] = ch;
    return TRUE;
}

wchar_t *tf_command_line(size_t count, const wchar_t *const *args) {
    wchar_t *out = HeapAlloc(GetProcessHeap(), 0, TF_COMMAND_LIMIT * sizeof(wchar_t));
    size_t length = 0;
    if (!out) return NULL;
    for (size_t i = 0; i < count; ++i) {
        if (i && !append(out, &length, L' ')) goto fail;
        if (!append(out, &length, L'"')) goto fail;
        const wchar_t *p = args[i];
        while (*p) {
            size_t slashes = 0;
            while (*p == L'\\') { ++slashes; ++p; }
            size_t emit = (*p == L'"' || !*p) ? slashes * 2 : slashes;
            while (emit--) if (!append(out, &length, L'\\')) goto fail;
            if (!*p) break;
            if (*p == L'"' && !append(out, &length, L'\\')) goto fail;
            if (!append(out, &length, *p++)) goto fail;
        }
        if (!append(out, &length, L'"')) goto fail;
    }
    out[length] = 0;
    return out;
fail:
    HeapFree(GetProcessHeap(), 0, out);
    return NULL;
}
