// Double-click launcher: asks for the game folder once (remembered in jogo.txt), runs setup.ps1 the first time (it builds the
// game code from that folder), then starts the game. HZ (60 or 120) is set at build time: Jogar-60Hz.exe / Jogar-120Hz.exe.
#include <windows.h>
#include <shlobj.h>
#include <stdio.h>
#include <string.h>

#ifndef HZ
#define HZ 60
#endif

static char g_dir[MAX_PATH];

static int exists(const char *p) { return GetFileAttributesA(p) != INVALID_FILE_ATTRIBUTES; }

static int game_ok(const char *game) {
    char p[MAX_PATH * 2];
    snprintf(p, sizeof p, "%s\\exefs\\main", game);
    if (!exists(p)) return 0;
    snprintf(p, sizeof p, "%s\\exefs\\sdk", game);
    return exists(p);
}

static int pick_folder(char *out) {
    CoInitialize(NULL);
    BROWSEINFOA bi = {0};
    bi.lpszTitle = "Escolha a pasta do seu jogo (a que tem as subpastas exefs e romfs)";
    bi.ulFlags = BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE;
    PIDLIST_ABSOLUTE pid = SHBrowseForFolderA(&bi);
    if (!pid) return 0;
    int ok = SHGetPathFromIDListA(pid, out) != 0;
    CoTaskMemFree(pid);
    return ok;
}

static void pause_msg(const char *m) {
    printf("\n%s\n\nPressione Enter para fechar.\n", m);
    getchar();
}

static int run_wait(char *cmd, const char *cwd) {
    STARTUPINFOA si = {sizeof si};
    PROCESS_INFORMATION pi;
    if (!CreateProcessA(NULL, cmd, NULL, NULL, FALSE, 0, NULL, cwd, &si, &pi)) return -1;
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD code = 1;
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hProcess);
    CloseHandle(pi.hThread);
    return (int)code;
}

int main(void) {
    GetModuleFileNameA(NULL, g_dir, sizeof g_dir);
    *strrchr(g_dir, '\\') = 0;
    SetCurrentDirectoryA(g_dir);

    char cfg[MAX_PATH + 16], game[MAX_PATH] = "";
    snprintf(cfg, sizeof cfg, "%s\\jogo.txt", g_dir);
    FILE *f = fopen(cfg, "rb");
    if (f) {
        if (fgets(game, sizeof game, f)) game[strcspn(game, "\r\n")] = 0;
        fclose(f);
    }
    while (!game_ok(game)) {
        if (!pick_folder(game)) return 0;
        if (!game_ok(game)) {
            MessageBoxA(NULL, "Essa pasta nao tem exefs\\main e exefs\\sdk. Escolha a pasta que tem as subpastas exefs e romfs.",
                        "Pasta do jogo", MB_ICONWARNING);
            game[0] = 0;
            continue;
        }
        f = fopen(cfg, "wb");
        if (f) { fputs(game, f); fclose(f); }
    }

    char lib[MAX_PATH + 16];
    snprintf(lib, sizeof lib, "%s\\lasgame.dll", g_dir);
    if (!exists(lib)) {
        printf("Primeira vez: gerando o codigo do jogo a partir dos seus arquivos.\nIsso demora (alguns minutos) e so acontece uma vez.\n\n");
        char cmd[MAX_PATH * 3];
        snprintf(cmd, sizeof cmd, "powershell -NoProfile -ExecutionPolicy Bypass -File \"%s\\setup.ps1\" -Game \"%s\"", g_dir, game);
        int r = run_wait(cmd, g_dir);
        if (r != 0 || !exists(lib)) { pause_msg("A configuracao falhou (veja a mensagem acima). Corrija e abra de novo."); return 1; }
    }

    // Verbose logs for collecting data, one set per session in logs\ (send that folder back):
    //   <ts>_<hz>hz_run.log       everything the game prints (GPU, settings, hangs, errors)
    //   <ts>_<hz>hz_play.csv      per update of a song: wall time, game clock, audio offset (microstutter in the game's own steps)
    //   <ts>_<hz>hz_mini.csv / _adjust.csv, _lumen.txt   mini-game clock, note adjust, speed of every Lumen movie (menus too)
    //   LARECOMP_LOG_HITCH_MS     every gap between two presented frames longer than 1.4 periods
    //   LARECOMP_LOG_PACE         what the game waits on (fences) and for how long
    char logs[MAX_PATH + 16], prefix[MAX_PATH + 64], tmp[MAX_PATH + 96];
    snprintf(logs, sizeof logs, "%s\\logs", g_dir);
    CreateDirectoryA(logs, NULL);
    SYSTEMTIME st;
    GetLocalTime(&st);
    snprintf(prefix, sizeof prefix, "%s\\%04d%02d%02d-%02d%02d%02d_%dhz", logs, st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond, HZ);
    SetEnvironmentVariableA("LARECOMP_TAIKO_CLOCK_LOG", prefix);
    snprintf(tmp, sizeof tmp, "%s_lumen.txt", prefix);
    SetEnvironmentVariableA("LARECOMP_TAIKO_LUMEN_LOG", tmp);
    snprintf(tmp, sizeof tmp, "%s_crumbs.txt", prefix);  // every file opened, button pressed, save mounted and sound started, with its time
    SetEnvironmentVariableA("LARECOMP_CRUMBS", tmp);
    SetEnvironmentVariableA("LARECOMP_LOG_HITCH_MS", HZ == 120 ? "12" : "24");
    SetEnvironmentVariableA("LARECOMP_LOG_PACE", "1");
    SetEnvironmentVariableA("LARECOMP_NO_LAUNCHER", "1");
    char hz[16];
    snprintf(hz, sizeof hz, "%d", HZ);
    SetEnvironmentVariableA("LARECOMP_TAIKO_HZ", hz);

    snprintf(tmp, sizeof tmp, "%s_run.log", prefix);
    SECURITY_ATTRIBUTES sa = {sizeof sa, NULL, TRUE};
    HANDLE log = CreateFileA(tmp, GENERIC_WRITE, FILE_SHARE_READ, &sa, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    char cmd[MAX_PATH * 3];
    snprintf(cmd, sizeof cmd, "\"%s\\lasrecomp.exe\" --play \"%s\"", g_dir, game);
    STARTUPINFOA si = {sizeof si};
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdOutput = si.hStdError = log;
    si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    PROCESS_INFORMATION pi;
    if (!CreateProcessA(NULL, cmd, NULL, NULL, TRUE, 0, NULL, g_dir, &si, &pi)) { pause_msg("Nao consegui abrir o jogo (lasrecomp.exe)."); return 1; }
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD code = 0;
    GetExitCodeProcess(pi.hProcess, &code);
    int r = (int)code;
    if (log != INVALID_HANDLE_VALUE) CloseHandle(log);
    if (r != 0) pause_msg("O jogo fechou com erro. Os registros estao na pasta logs, ao lado do programa: mande ela.");
    return r;
}
