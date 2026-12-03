/*
 * steamwebhelper wrapper for Windows Steam under Wine on macOS.
 *
 * Install: rename Valve's steamwebhelper.exe to steamwebhelper_real.exe and
 * put this binary in its place (in every bin/cef/cef.win* directory).
 *
 * It re-launches the real helper with its original arguments plus flags that
 * keep Chromium's GPU and network work inside the browser process:
 *   --disable-gpu --single-process   -> avoids the black window (Wine's mac
 *     driver can't present a separate GPU process) and the broken winsock SSL
 *     path in Chromium's separate network process.
 * Appended last so they win over Valve's --valve-enable-site-isolation.
 *
 * Approach after ramiabih/play-windows-steam-on-mac and
 * notpop/steam-on-m1-wine (both MIT). Build:
 *   x86_64-w64-mingw32-gcc -O2 -municode -mwindows -o steamwebhelper.exe steamwebhelper-wrapper.c
 */
#include <windows.h>
#include <wchar.h>
#include <stdlib.h>

static const wchar_t *EXTRA =
    L" --disable-gpu --single-process"
    L" --disable-features=IsolateOrigins,site-per-process,SpareRendererForSitePerProcess";

/* Skip argv[0] in a raw Windows command line, honouring quotes. */
static const wchar_t *skip_argv0(const wchar_t *p) {
    if (*p == L'"') {
        p++;
        while (*p && *p != L'"') p++;
        if (*p == L'"') p++;
    } else {
        while (*p && *p != L' ' && *p != L'\t') p++;
    }
    return p; /* points at the separator before the args (or at NUL) */
}

int WINAPI wWinMain(HINSTANCE h, HINSTANCE prev, LPWSTR unused, int show) {
    (void)h; (void)prev; (void)unused; (void)show;

    wchar_t self[MAX_PATH * 2];
    DWORD n = GetModuleFileNameW(NULL, self, (DWORD)(sizeof self / sizeof self[0]));
    if (n == 0 || n >= sizeof self / sizeof self[0]) return 1;

    wchar_t *slash = wcsrchr(self, L'\\');
    if (!slash) return 1;
    slash[1] = L'\0';

    wchar_t real[MAX_PATH * 2];
    if (_snwprintf(real, sizeof real / sizeof real[0], L"%lssteamwebhelper_real.exe", self) < 0) return 1;

    const wchar_t *args = skip_argv0(GetCommandLineW());
    /* Child processes (--type=renderer etc.) shouldn't exist with
       --single-process, but if Chromium spawns any, pass them through untouched. */
    int is_child = wcsstr(args, L"--type=") != NULL;

    size_t len = wcslen(real) + wcslen(args) + wcslen(EXTRA) + 8;
    wchar_t *cmd = (wchar_t *)calloc(len, sizeof(wchar_t));
    if (!cmd) return 1;
    _snwprintf(cmd, len, L"\"%ls\"%ls%ls", real, args, is_child ? L"" : EXTRA);

    STARTUPINFOW si; PROCESS_INFORMATION pi;
    ZeroMemory(&si, sizeof si); si.cb = sizeof si;
    ZeroMemory(&pi, sizeof pi);
    if (!CreateProcessW(real, cmd, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi)) {
        free(cmd);
        return 2;
    }
    free(cmd);
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD code = 1;
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return (int)code;
}
