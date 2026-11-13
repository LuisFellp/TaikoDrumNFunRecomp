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
#include "../settings.h"

#define TAIKO_STEP_ADDR UINT64_C(0x70007991b0)
#define TAIKO_STEP_BITS UINT64_C(0x4030aab06eb2bb29)  // 16.666754645 ms

// What tools/patches_taiko.py's Lumen patch multiplies each movie's per-update frame advance by: 1 at 60 Hz, 0.5 at 120.
float taiko_lumen_scale = 1.0f;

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
}
