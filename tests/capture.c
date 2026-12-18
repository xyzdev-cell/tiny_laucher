#include <windows.h>
#include <shellapi.h>
#include <wchar.h>

static BOOL write_bytes(HANDLE file, const void *data, DWORD length) {
    DWORD written;
    return WriteFile(file, data, length, &written, NULL) && written == length;
}

static BOOL write_string(HANDLE file, const wchar_t *value) {
    DWORD length = (DWORD)wcslen(value);
    return write_bytes(file, &length, sizeof(length)) && write_bytes(file, value, length * sizeof(wchar_t));
}

int WINAPI wWinMain(HINSTANCE a, HINSTANCE b, PWSTR c, int d) {
    (void)a; (void)b; (void)c; (void)d;
    wchar_t path[32768], cwd[32768], delay[32];
    if (!GetEnvironmentVariableW(L"TF_CAPTURE_PATH", path, 32768)) return 10;
    if (!GetCurrentDirectoryW(32768, cwd)) return 11;
    int argc;
    wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (!argv) return 12;
    HANDLE file = CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
    if (file == INVALID_HANDLE_VALUE) { LocalFree(argv); return 13; }
    BOOL ok = write_bytes(file, &argc, sizeof(argc)) && write_string(file, cwd);
    for (int i = 0; i < argc && ok; ++i) ok = write_string(file, argv[i]);
    CloseHandle(file);
    LocalFree(argv);
    if (!ok) return 14;
    if (GetEnvironmentVariableW(L"TF_TEST_DELAY", delay, 32)) Sleep(wcstoul(delay, NULL, 10));
    return 37;
}
