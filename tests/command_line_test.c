#include "../src/command_line.h"
#include <shellapi.h>
#include <stdio.h>
#include <wchar.h>

static int check(size_t count, const wchar_t *const *args) {
    wchar_t *line = tf_command_line(count, args);
    int argc;
    if (!line) return 1;
    wchar_t **argv = CommandLineToArgvW(line, &argc);
    int bad = !argv || argc != (int)count;
    if (!bad) for (size_t i = 0; i < count; ++i) if (wcscmp(args[i], argv[i])) bad = 1;
    if (argv) LocalFree(argv);
    HeapFree(GetProcessHeap(), 0, line);
    return bad;
}

int wmain(void) {
    const wchar_t *args[] = { L"C:\\Program Files\\capture.exe", L"", L"a b", L"a\"b", L"\\",
        L"\\\\\"", L"C:\\a b\\", L"--install", L"\t", L"\x4e2d\x6587" };
    if (check(sizeof(args) / sizeof(args[0]), args)) return 1;
    unsigned int state = 1234567;
    const wchar_t alphabet[] = L"ab \\\"\t\x4e2d";
    for (int sample = 0; sample < 5000; ++sample) {
        wchar_t value[80];
        state = state * 1664525u + 1013904223u;
        size_t length = state % 79;
        for (size_t i = 0; i < length; ++i) {
            state = state * 1664525u + 1013904223u;
            value[i] = alphabet[state % (sizeof(alphabet) / sizeof(alphabet[0]) - 1)];
        }
        value[length] = 0;
        const wchar_t *sample_args[] = { args[0], value, L"tail" };
        if (check(3, sample_args)) return 2;
    }
    wchar_t *large = HeapAlloc(GetProcessHeap(), 0, 32768 * sizeof(wchar_t));
    if (!large) return 3;
    for (int i = 0; i < 32767; ++i) large[i] = L'x';
    large[32767] = 0;
    const wchar_t *overflow[] = { L"exe", large };
    wchar_t *line = tf_command_line(2, overflow);
    HeapFree(GetProcessHeap(), 0, large);
    if (line) { HeapFree(GetProcessHeap(), 0, line); return 4; }
    puts("Command line: edge cases, 5000 generated round trips, overflow passed.");
    return 0;
}
