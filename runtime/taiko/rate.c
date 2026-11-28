// The Taiko update rate: 60 (the Switch's) or 120 Hz, from larecomp.ini (taiko_hz) or LARECOMP_TAIKO_HZ.
//
// The game advances its world one fixed step per presented frame (App::EnsoGameManager's update, FUN_70001d9870 /
// FUN_70001db1f0: frames += 1; playTime = frames x step, then pulled to the audio position), so the update rate is the
// present rate and the step is the one constant that says how long a frame is:
//   main + 0x7991b0, a double, 16.666754645 ms (bits 0x4030aab06eb2bb29); its four uses, at 70001da624 / 70001da64c
//   (frames -> time) and 70001db2e8 / 70001db4cc (time -> frames), are all that clock.
// At 120 Hz it is halved: the exponent less one is exactly half, so no rounding is added to the time. Nothing here touches
// the dump or the generated code: the constant is changed in the loaded image, behind a check of its original value.
//
// What else a rate change needs is in tools/patches_taiko.py (the Lumen movies' accumulator, taiko_lumen_scale below).
// Not changed, on purpose: the judgment's windows (milliseconds in the fumen), the saved note adjust (4.16668 ms units) and
// every other duration or tolerance in ms. The mini-game's own clock and the calibration screen's measurement are not
// ported yet (they still step 16.67 ms per update): at 120 Hz they would run fast.
#include <stdlib.h>
#include <string.h>

#include "../rt.h"
#include "../breadcrumb.h"
void kernel_alias_usage(uint64_t *used, int *ranges, uint64_t *largest_free);  // kernel.c
#include "../settings.h"

#define TAIKO_STEP_ADDR UINT64_C(0x70007991b0)
#define TAIKO_STEP_BITS UINT64_C(0x4030aab06eb2bb29)  // 16.666754645 ms

// What tools/patches_taiko.py's Lumen patch multiplies each movie's per-update frame advance by: 1 at 60 Hz, 0.5 at 120.
float taiko_lumen_scale = 1.0f;
int taiko_rate_mul = 1;  // updates per 60 Hz update (1 or 2): the game's waits counted in updates are multiplied by it (patches_taiko.py)
int taiko_calib_mul = 1;  // the calibration screen's updates per 60 Hz update; 2 only at 120 Hz with LARECOMP_TAIKO_CALIB=1 (patches_taiko.py)
float taiko_mini_scale = 1.0f;  // the mini-game clock's step per update, as a fraction of its 60 Hz value (patches_taiko.py)

int taiko_update_hz(void) {
    static int hz;
    if (!hz) {
        const char *e = getenv("LARECOMP_TAIKO_HZ");
        int want = e && *e ? atoi(e) : g_settings.taiko_hz;
        hz = want == 120 ? 120 : 60;
        if (want != 60 && want != 120) LOG("[taiko] update rate %d is not supported (60 or 120): using 60\n", want);
        if (hz != 60) LOG("[taiko] update rate %d Hz\n", hz);
    }
    return hz;
}

// The period of the virtual display the game's presents wait on (runtime/hle/vi.c, runtime/nvn/objects.c, runtime/nvn/pace.c).
uint64_t taiko_vsync_period_ns(void) {
    return taiko_update_hz() == 120 ? 8333333 : 16666667;
}

// After the modules are loaded and relocated (runtime/taiko/stubs.c rando_boot).
void taiko_rate_boot(void) {
    if (taiko_update_hz() != 120) return;
    uint64_t *step = (uint64_t *)(uintptr_t)TAIKO_STEP_ADDR;
    if (*step != TAIKO_STEP_BITS) FATAL("[taiko] the play clock's step is not where it is expected (%#llx there)\n", (unsigned long long)*step);
    *step = TAIKO_STEP_BITS - (UINT64_C(1) << 52);  // exponent less one: exactly 8.3333773225 ms
    double v;
    memcpy(&v, step, sizeof v);
    LOG("[taiko] play clock step %.10f ms (was 16.666754645)\n", v);
    taiko_lumen_scale = 0.5f;
    taiko_mini_scale = 0.5f;
    const char *w = getenv("LARECOMP_TAIKO_WAITS");  // research only: 0 = the update-counted waits unpatched (they then run 2x fast at 120 Hz)
    taiko_rate_mul = w && !atoi(w) ? 1 : 2;
    const char *cal = getenv("LARECOMP_TAIKO_CALIB");  // opt-in, not approved as a default yet
    taiko_calib_mul = cal && atoi(cal) ? 2 : 1;
    if (taiko_calib_mul == 2) LOG("[taiko] calibration screen at the 120 Hz rate (LARECOMP_TAIKO_CALIB)\n");
    const char *ms = getenv("LARECOMP_TAIKO_MINI_SCALE");  // research only: 1 = the mini-game clock unpatched (it then runs 2x at 120 Hz)
    if (ms && *ms) {
        taiko_mini_scale = (float)atof(ms);
        LOG("[taiko] LARECOMP_TAIKO_MINI_SCALE: mini-game step scale %.3f (default 0.5 at 120 Hz)\n", taiko_mini_scale);
    }
}

// Optional probe, called by the Lumen patch before the accumulator add (LARECOMP_TAIKO_LUMEN_LOG=<file>): each movie's own
// clock (the ms the movie reports, +0xa0 of its state) against the wall clock, summarised every 5 s. At the right rate every
// fixed-rate movie reads 1.0 whatever the update rate; the tempo-synced ones read the same as at 60 Hz.
#include <stdio.h>
#ifdef _WIN32
#include <windows.h>
#endif
typedef struct { uint64_t key, n, w0, w1; float t0, t1; double dw, dt; uint64_t nd; } MovieAgg;  // (dw, dt: ms of wall and of movie clock summed over consecutive updates only)
#define NMOV 16384
static MovieAgg g_mov[NMOV];

static uint64_t probe_now_ns(void) {
#ifdef _WIN32
    static LARGE_INTEGER f;
    LARGE_INTEGER t;
    if (!f.QuadPart) QueryPerformanceFrequency(&f);
    QueryPerformanceCounter(&t);
    return (uint64_t)((double)t.QuadPart * 1e9 / (double)f.QuadPart);
#else
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ull + ts.tv_nsec;
#endif
}

void taiko_lumen_probe(Cpu *c) {  // x8 = &state->accumulator (+0x9c): the movie's ms clock is the float after it
    static const char *path;
    static int init;
    if (!init) { path = getenv("LARECOMP_TAIKO_LUMEN_LOG"); init = 1; }
    if (!path || !*path) return;
    uint64_t key = c->x[8] - 0x9c, w = probe_now_ns();
    float t = *(float *)(uintptr_t)(c->x[8] + 4);
    uint32_t i = (uint32_t)((key >> 4) * 2654435761u) % NMOV;
    for (int k = 0; k < NMOV; k++, i = (i + 1) % NMOV) {
        if (g_mov[i].key == key) break;
        if (!g_mov[i].key) { g_mov[i].key = key; g_mov[i].w0 = w; g_mov[i].t0 = t; break; }
    }
    if (g_mov[i].key == key) {
        MovieAgg *m = &g_mov[i];
        double dwm = (double)(w - m->w1) / 1e6, dtm = (double)t - (double)m->t1;
        if (m->n && dwm < 50.0 && dtm >= 0.0) { m->dw += dwm; m->dt += dtm; m->nd++; }  // (a new movie in a reused slot, or a pause: skipped)
        m->n++; m->w1 = w; m->t1 = t;
    }
    static uint64_t last;
    if (w - last > 5000000000ull) {
        last = w;
        FILE *f = fopen(path, "w");
        if (!f) return;
        fprintf(f, "movie updates wall_ms movie_ms speed(movie_ms/wall_ms) consecutive_updates\n");
        for (int j = 0; j < NMOV; j++) {
            if (!g_mov[j].key || g_mov[j].n < 2) continue;
            fprintf(f, "%llx %llu %.1f %.1f %.3f %llu\n", (unsigned long long)g_mov[j].key, (unsigned long long)g_mov[j].n, g_mov[j].dw, g_mov[j].dt,
                    g_mov[j].dw > 0 ? g_mov[j].dt / g_mov[j].dw : 0.0, (unsigned long long)g_mov[j].nd);
        }
        fclose(f);
    }
}

// ---- Optional clock log (LARECOMP_TAIKO_CLOCK_LOG=<prefix>; probes in tools/patches_taiko.py)
//   <prefix>_play.csv   wall_ns, which update, frame count, play clock (ms), audio offset (ms), audio base (ms)
//   <prefix>_mini.csv   wall_ns, mini-game clock (ms), its audio offset (ms), update count
//   <prefix>_adjust.csv wall_ns, player, note adjust in ms as handed to the judgment
// Field offsets as read from the game (App::EnsoGameManager +0x5a0 frames, +0x598 clock, +0x5a8 offset, +0x590 base; the
// mini-game object +0x94 clock, +0x98 offset, +0xa0 count).
static FILE *g_log_play, *g_log_mini, *g_log_adj;

static int clock_log_on(void) {
    static int state;  // 0 not asked, 1 off, 2 on
    if (state) return state == 2;
    const char *e = getenv("LARECOMP_TAIKO_CLOCK_LOG");
    state = 1;
    if (!e || !*e) return 0;
    char n[600];
    snprintf(n, sizeof n, "%s_play.csv", e);
    g_log_play = fopen(n, "w");
    snprintf(n, sizeof n, "%s_mini.csv", e);
    g_log_mini = fopen(n, "w");
    snprintf(n, sizeof n, "%s_adjust.csv", e);
    g_log_adj = fopen(n, "w");
    if (!g_log_play || !g_log_mini || !g_log_adj) return 0;
    fprintf(g_log_play, "wall_ns,id,frames,clock_ms,offset_ms,base_ms\n");
    fprintf(g_log_mini, "wall_ns,clock_ms,offset_ms,n\n");
    fprintf(g_log_adj, "wall_ns,player,adjust_ms\n");
    state = 2;
    LOG("[taiko] clock log on: %s_*.csv\n", e);
    return 1;
}

static void log_flush(void) {
    static uint64_t last;
    uint64_t t = probe_now_ns();
    if (t - last > 1000000000ull) { fflush(g_log_play); fflush(g_log_mini); fflush(g_log_adj); last = t; }
}

void taiko_probe_play(Cpu *c, int id) {
    if (!clock_log_on()) return;
    uint64_t o = c->x[0];
    fprintf(g_log_play, "%llu,%d,%d,%.6f,%.6f,%.6f\n", (unsigned long long)probe_now_ns(), id, *(int *)(uintptr_t)(o + 0x5a0),
            *(double *)(uintptr_t)(o + 0x598), *(double *)(uintptr_t)(o + 0x5a8), *(double *)(uintptr_t)(o + 0x590));
    log_flush();
}

void taiko_probe_mini(Cpu *c, int unused) {
    (void)unused;
    if (!clock_log_on()) return;
    uint64_t o = c->x[0];
    fprintf(g_log_mini, "%llu,%.6f,%.6f,%d\n", (unsigned long long)probe_now_ns(), *(float *)(uintptr_t)(o + 0x94),
            *(float *)(uintptr_t)(o + 0x98), *(int *)(uintptr_t)(o + 0xa0));
    log_flush();
}

void taiko_probe_adjust(Cpu *c, int unused) {  // f_70002525c0 (player, s0 = ms, w1 = player index)
    (void)unused;
    if (!clock_log_on()) return;
    float ms;
    memcpy(&ms, &c->v[0], 4);
    fprintf(g_log_adj, "%llu,%u,%.4f\n", (unsigned long long)probe_now_ns(), (unsigned)c->x[1], ms);
    log_flush();
}

// (tools/patches_taiko.py PROBES) The block allocator's two SDK calls, whose results the game ignores: say when one fails. x21 = the size in
// bytes, [sp+8] = the address AllocateAddressRegion returned (0 if it failed).
void taiko_probe_alloc(Cpu *c, int call) {
    uint32_t r = (uint32_t)c->x[0];
    if (!r) return;
    uint64_t addr = *(uint64_t *)(uintptr_t)(c->sp + 8), size = c->x[21];
    uint64_t used = 0, gap = 0;
    int n = 0;
    kernel_alias_usage(&used, &n, &gap);
    LOG("[alloc] %s FAILED: result 0x%x, size 0x%llx, addr 0x%llx; alias region: %llu MB mapped in %d ranges, largest free %llu MB\n",
        call == 1 ? "nn::os::AllocateAddressRegion" : "nn::os::AllocateMemoryPages", r, (unsigned long long)size, (unsigned long long)addr,
        (unsigned long long)(used >> 20), n, (unsigned long long)(gap >> 20));
    breadcrumb("ALLOC FAILED call %d result 0x%x size 0x%llx (alias %llu MB mapped, largest free %llu MB)", call, r, (unsigned long long)size,
               (unsigned long long)(used >> 20), (unsigned long long)(gap >> 20));
}

// (tools/patches_taiko.py PROBES, research) the mode scene's start gate: logs each change of each condition, and how many times it was asked.
int taiko_gate_mode(void) { return (int)*(volatile uint32_t *)(uintptr_t)(MAIN_BASE + 0x1759c98); }
void taiko_probe_gate(Cpu *c, int which) {
    static int on = -1;
    if (on < 0) on = getenv("LARECOMP_GATE_LOG") && atoi(getenv("LARECOMP_GATE_LOG")) != 0;
    if (!on) return;
    if (which == 0) {  // the state machine: one line per change, per object
        static struct { uint64_t obj; int state; unsigned updates; } m[512];
        int state = (int)(uint32_t)c->x[8];
        for (int i = 0; i < 512; i++) {
            if (m[i].obj && m[i].obj != c->x[20]) continue;
            if (!m[i].obj) { m[i].obj = c->x[20]; m[i].state = -1; }
            m[i].updates++;
            if (m[i].state != state) {
                extern int taiko_gate_mode(void);
                breadcrumb("scene %llx state %d -> %d after %u updates (mode %d)", (unsigned long long)c->x[20], m[i].state, state, m[i].updates, taiko_gate_mode());
                {
                    uint64_t vt = *(uint64_t *)(uintptr_t)c->x[20];
                    breadcrumb("scene %llx vtable %llx slot48 %llx slot30 %llx", (unsigned long long)c->x[20], (unsigned long long)vt,
                               (unsigned long long)*(uint64_t *)(uintptr_t)(vt + 0x48), (unsigned long long)*(uint64_t *)(uintptr_t)(vt + 0x30));
                }
                m[i].state = state, m[i].updates = 0;
            }
            return;
        }
        return;
    }
    if (which == 3) {  // play scene end flags
        static int prev = -1;
        const uint8_t *o = (const uint8_t *)(uintptr_t)c->x[8];
        int f = o[0x560] | o[0x568] << 1 | o[0x569] << 2;
        if (f != prev) { breadcrumb("play end flags 560=%d 568=%d 569=%d", o[0x560], o[0x568], o[0x569]); prev = f; }
        return;
    }
    if (which == 4) {
        static int prev564 = -1;
        static uint32_t prevc;
        int st = *(const int *)(uintptr_t)(c->x[8] + 0x564);
        uint32_t cnt = *(const uint32_t *)(uintptr_t)(c->x[19] + 0x5c4);
        if (st != prev564 || cnt < prevc) { breadcrumb("play end state 564=%d counter=%u (was %u)", st, cnt, prevc); prev564 = st; }
        prevc = cnt;
        return;
    }
    if (which == 5 || which == 6) {
        static uint64_t seen[2];
        uint64_t lr = c->x[30];
        if (lr != seen[which - 5]) { breadcrumb("play end %s from lr %llx w1=%u", which == 5 ? "set53a" : "step", (unsigned long long)lr, (uint32_t)c->x[1]); seen[which - 5] = lr; }
        return;
    }
    static int last[3] = {-1, -1, -1};
    static unsigned asked[3];
    int v = (int)(which == 1 ? c->x[0] : c->x[21]) & 1;
    asked[which]++;
    if (v != last[which]) {
        breadcrumb("gate %s = %d (asked %u times so far)", which == 1 ? "CanStart" : "ready+a8", v, asked[which]);
        last[which] = v;
    }
}

// (tools/patches_taiko.py PROBES) the calibration metronome's beat: when, for the 60 / 120 Hz comparison
void taiko_probe_calib(Cpu *c, int unused) {
    (void)c, (void)unused;
    static int on = -1;
    if (on < 0) on = getenv("LARECOMP_GATE_LOG") && atoi(getenv("LARECOMP_GATE_LOG")) != 0;
    if (on) breadcrumb("calibration beat");
}
