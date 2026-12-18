#include "command_line.h"
#include <shellapi.h>
#include <stdio.h>
#include <wchar.h>

enum { TF_USAGE = 2, TF_TARGET = 3, TF_START = 4, TF_WAIT = 5 };

static int error(const wchar_t *message, const wchar_t *path, DWORD code, int result) {
    wchar_t *system = NULL;
    wchar_t text[4096];
    if (code) FormatMessageW(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM |
        FORMAT_MESSAGE_IGNORE_INSERTS, NULL, code, 0, (wchar_t *)&system, 0, NULL);
    _snwprintf_s(text, 4096, _TRUNCATE, L"%ls\n%ls\n%ls", message,
        path ? path : L"", system ? system : L"");
    MessageBoxW(NULL, text, L"tiny-forward", MB_OK | MB_ICONERROR);
    if (system) LocalFree(system);
    return result;
}

static const wchar_t *basename_of(const wchar_t *path) {
    const wchar_t *name = path;
    for (; *path; ++path) if (*path == L'\\' || *path == L'/') name = path + 1;
    return name;
}

static BOOL absolute(const wchar_t *path) {
    return ((path[0] && path[1] == L':' && (path[2] == L'\\' || path[2] == L'/')) ||
        (path[0] == L'\\' && path[1] == L'\\'));
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR command, int show) {
    (void)instance; (void)previous; (void)command; (void)show;
    int argc = 0, result = TF_USAGE;
    wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    const wchar_t **out = NULL, **fixed = NULL, **file = NULL;
    const wchar_t *target = NULL, *image = NULL;
    wchar_t *full = NULL, *line = NULL;
    size_t fixed_count = 0, file_count = 0, count = 0;
    BOOL wait = FALSE, notepad = FALSE, separator = FALSE;
    int first = argc;
    if (!argv) return error(L"Cannot parse command line.", NULL, GetLastError(), TF_USAGE);
    if (argc == 1 || (argc == 2 && !wcscmp(argv[1], L"--help"))) {
        MessageBoxW(NULL, L"tiny-forward 0.1.0\n\n"
            L"--target <absolute exe> [--ifeo <image.exe>] [--wait]\n"
            L"[--arg <value>]... [--file-arg <value>]... [--notepad]\n"
            L"-- [original exe, if IFEO] [arguments...]\n\n"
            L"--wait waits for the child process. --file-arg is added only\n"
            L"when input arguments exist. --notepad accepts zero or one file.\n"
            L"Registry setup is handled by separate PowerShell scripts.",
            L"tiny-forward", MB_OK | MB_ICONINFORMATION);
        result = 0; goto done;
    }
    out = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, (size_t)(argc + 1) * sizeof(*out));
    fixed = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, (size_t)argc * sizeof(*fixed));
    file = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, (size_t)argc * sizeof(*file));
    if (!out || !fixed || !file) goto memory_error;
    for (int i = 1; i < argc; ++i) {
        const wchar_t *option = argv[i];
        if (!wcscmp(option, L"--")) { first = i + 1; separator = TRUE; break; }
        if (!wcscmp(option, L"--wait")) { wait = TRUE; continue; }
        if (!wcscmp(option, L"--notepad")) { notepad = TRUE; continue; }
        if (i + 1 >= argc) goto usage_error;
        if (!wcscmp(option, L"--target")) { if (target) goto usage_error; target = argv[++i]; }
        else if (!wcscmp(option, L"--ifeo")) { if (image) goto usage_error; image = argv[++i]; }
        else if (!wcscmp(option, L"--arg")) fixed[fixed_count++] = argv[++i];
        else if (!wcscmp(option, L"--file-arg")) file[file_count++] = argv[++i];
        else goto usage_error;
    }
    if (!target || !separator || !absolute(target)) goto usage_error;
    if (image) {
        if (!*image || wcscmp(image, basename_of(image)) || first >= argc ||
            _wcsicmp(basename_of(argv[first]), image)) goto usage_error;
        ++first;
    }
    if (notepad && (argc - first > 1 ||
        (first < argc && (!*argv[first] || argv[first][0] == L'/')))) goto usage_error;
    /* Resolve a document against the caller's cwd, including names starting '-'. */
    if (notepad && first < argc) {
        DWORD size = GetFullPathNameW(argv[first], 0, NULL, NULL);
        if (!size) { result = error(L"Invalid document path.", argv[first], GetLastError(), TF_USAGE); goto done; }
        full = HeapAlloc(GetProcessHeap(), 0, (size_t)size * sizeof(wchar_t));
        if (!full) goto memory_error;
        DWORD written = GetFullPathNameW(argv[first], size, full, NULL);
        if (!written || written >= size) { result = error(L"Invalid document path.", argv[first], GetLastError(), TF_USAGE); goto done; }
    }
    {
        DWORD attributes = GetFileAttributesW(target);
        if (attributes == INVALID_FILE_ATTRIBUTES) {
            result = error(L"Target executable is unavailable.", target, GetLastError(), TF_TARGET); goto done;
        }
        if (attributes & FILE_ATTRIBUTE_DIRECTORY) {
            result = error(L"Target must be an executable file.", target, 0, TF_TARGET); goto done;
        }
        wchar_t self[32768];
        DWORD size = GetModuleFileNameW(NULL, self, 32768);
        if (!size || size >= 32768) { result = error(L"Cannot resolve launcher path.", NULL, GetLastError(), TF_TARGET); goto done; }
        /* Compare file identities, covering aliases, hardlinks and relative '..'. */
        HANDLE self_handle = CreateFileW(self, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
        HANDLE target_handle = CreateFileW(target, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
        BY_HANDLE_FILE_INFORMATION a, b;
        BOOL same = self_handle != INVALID_HANDLE_VALUE && target_handle != INVALID_HANDLE_VALUE &&
            GetFileInformationByHandle(self_handle, &a) && GetFileInformationByHandle(target_handle, &b) &&
            a.dwVolumeSerialNumber == b.dwVolumeSerialNumber && a.nFileIndexHigh == b.nFileIndexHigh && a.nFileIndexLow == b.nFileIndexLow;
        if (self_handle != INVALID_HANDLE_VALUE) CloseHandle(self_handle);
        if (target_handle != INVALID_HANDLE_VALUE) CloseHandle(target_handle);
        if (same || (image && !_wcsicmp(basename_of(target), image))) {
            result = error(L"Target would recurse into the launcher or intercepted image.", target, 0, TF_TARGET); goto done;
        }
    }
    out[count++] = target;
    for (size_t i = 0; i < fixed_count; ++i) out[count++] = fixed[i];
    if (first < argc) for (size_t i = 0; i < file_count; ++i) out[count++] = file[i];
    for (int i = first; i < argc; ++i) out[count++] = full ? full : argv[i];
    line = tf_command_line(count, out);
    if (!line) goto memory_error;
    {
        STARTUPINFOW startup = {0};
        PROCESS_INFORMATION process = {0};
        startup.cb = sizeof(startup);
        if (!CreateProcessW(target, line, NULL, NULL, FALSE, 0, NULL, NULL, &startup, &process)) {
            result = error(L"Cannot start target executable.", target, GetLastError(), TF_START); goto done;
        }
        CloseHandle(process.hThread);
        result = 0;
        if (wait) {
            DWORD exit_code;
            if (WaitForSingleObject(process.hProcess, INFINITE) != WAIT_OBJECT_0 ||
                !GetExitCodeProcess(process.hProcess, &exit_code)) {
                result = error(L"Cannot wait for target process.", target, GetLastError(), TF_WAIT);
            } else result = (int)exit_code;
        }
        CloseHandle(process.hProcess);
    }
    goto done;
usage_error:
    result = error(L"Invalid arguments. Use --help. In --notepad mode, quote one file path; printing and other slash options are unsupported.", NULL, 0, TF_USAGE);
    goto done;
memory_error:
    result = error(L"Out of memory or command line exceeds the Windows length limit.", NULL, 0, TF_USAGE);
done:
    if (line) HeapFree(GetProcessHeap(), 0, line);
    if (full) HeapFree(GetProcessHeap(), 0, full);
    if (file) HeapFree(GetProcessHeap(), 0, file);
    if (fixed) HeapFree(GetProcessHeap(), 0, fixed);
    if (out) HeapFree(GetProcessHeap(), 0, out);
    LocalFree(argv);
    return result;
}
