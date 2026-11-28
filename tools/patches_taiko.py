"""Per-instruction replacements for the Taiko no Tatsujin: Drum 'n' Fun! main module (gen.py --game taiko).

Bound to one build: main build ID 138A063437CB14AB (the Switch release this port is made from). Every patch checks the
original instruction word, so a different build fails loudly instead of patching the wrong place.

Lumen movies (the UI and the play screen's lane / hit effects) advance in the accumulator of the movie update,
FUN_7000645ac8: each update adds the movie's file frame rate (60) to an accumulator and steps one frame per time the
accumulator reaches the movie's rate value (60 for a fixed-frame-rate movie, 5400 / bpm for a tempo-synced one), so frames
per update = file rate / value, one update = 1/60 s. At 120 updates a second a movie must add half per update. The add is
one instruction, at 0x7000645c8c (fadd s0, s8, s0: s8 = the file rate, s0 = the accumulator); the patch scales s8 by
taiko_lumen_scale (runtime/taiko/rate.c: 1.0 at 60 Hz, 0.5 at 120) first. At 60 Hz the scale is 1 and nothing changes.
taiko_lumen_probe is an optional measurement (LARECOMP_TAIKO_LUMEN_LOG), off unless that variable is set.
"""
import struct

BUILD_ID_PREFIX = '138A063437CB14AB'
LUMEN_ACC_ADD = 0x7000645c8c
FADD_S0_S8_S0 = 0x1e202900

MINI_STEP_LOADS = (0x70000d25b4, 0x70000d25d0)  # ldr s1, [x8, #0xb34] in the mini-game clock update FUN_70000d2540
LDR_S1_X8_B34 = 0xbd4b3501

HOOKS = {}
PATCHES = {}


def check_build(build_id):
    if not build_id.upper().startswith(BUILD_ID_PREFIX):
        raise SystemExit(f'patches_taiko: main build ID {build_id[:16]}, these patches are for {BUILD_ID_PREFIX}')


def _lumen_acc(gen, a):
    w = struct.unpack_from('<I', gen.nso.image, a - gen.base)[0]
    assert w == FADD_S0_S8_S0, hex(w)
    return ('{ extern float taiko_lumen_scale; extern void taiko_lumen_probe(Cpu *); taiko_lumen_probe(c); '
            'if (taiko_lumen_scale != 1.0f) { float f_; memcpy(&f_, &c->v[8], 4); f_ *= taiko_lumen_scale; '
            '__uint128_t r_ = 0; memcpy(&r_, &f_, 4); c->v[8] = r_; } '
            'fp_op_s(c, FOP_ADD, 0, 8, 0); }'
            f'  /* {a:#x}: fadd s0, s8, s0 - Lumen movie accumulator at the configured update rate */')


PATCHES[LUMEN_ACC_ADD] = _lumen_acc


# The mini-game's clock, FUN_70000d2540: each update adds the float at 0x7000797b34 (16.6667 ms, one 60 Hz update) to its time
# (+0x94), through `ldr s1, [x8, #0xb34]` at 0x70000d25b4 and 0x70000d25d0 (the two paths of the update). At 120 updates a
# second the step is half. ONLY these two loads are scaled: the constant itself is also the one-frame tolerance, in ms, at
# 0x70000a9940 and 0x700024dec0, which must stay 16.6667 (they are not patched and keep reading the original value).
# The jump limit (23 ms) and the audio-pull period (every 10 updates) of that function are left as they are.
def _mini_step(gen, a):
    w = struct.unpack_from('<I', gen.nso.image, a - gen.base)[0]
    assert w == LDR_S1_X8_B34, hex(w)
    return ('{ uint64_t ea = c->x[8] + 0xb34ull; c->v[1] = LD32(ea); '
            '{ extern float taiko_mini_scale; if (taiko_mini_scale != 1.0f) { float f_; memcpy(&f_, &c->v[1], 4); f_ *= taiko_mini_scale; '
            '__uint128_t r_ = 0; memcpy(&r_, &f_, 4); c->v[1] = r_; } } }'
            f'  /* {a:#x}: mini-game clock step at the configured update rate */')


for _a in MINI_STEP_LOADS:
    PATCHES[_a] = _mini_step


# PROBES: a call placed before an instruction, which then runs unchanged (gen.py). Measurement only: each does nothing unless
# LARECOMP_TAIKO_CLOCK_LOG=<prefix> is set (runtime/taiko/rate.c): the play clock at each update (App::EnsoGameManager's
# update, two variants), the mini-game clock at each update, and the note adjust in ms handed to each player.
PROBES = {}


def _probe(call):
    def f(gen, a):
        return f'{{ extern void {call.split("(")[0]}(Cpu *, int); {call}; }}  /* {a:#x}: measurement probe */'
    return f


PROBES[0x70001d9870] = _probe('taiko_probe_play(c, 1)')
PROBES[0x70001db1f0] = _probe('taiko_probe_play(c, 2)')
PROBES[0x70000d2540] = _probe('taiko_probe_mini(c, 0)')
PROBES[0x70002525c0] = _probe('taiko_probe_adjust(c, 0)')


# The crash of the results screen: the game's 64 KB-block allocator (FUN_70005f87c0) calls nn::os::AllocateAddressRegion and then
# nn::os::AllocateMemoryPages and IGNORES both results, so a failure leaves a null page that FUN_70005f54f0 / FUN_70005f7850 use. These two probes
# report a failure (the Result, the size, the address, the alias region's usage): runtime/taiko/rate.c taiko_probe_alloc. Silent when they succeed.
PROBES[0x70005f88f4] = _probe('taiko_probe_alloc(c, 1)')  # right after bl AllocateAddressRegion (w0 = its Result)
PROBES[0x70005f8900] = _probe('taiko_probe_alloc(c, 2)')  # right after bl AllocateMemoryPages

# Research (LARECOMP_GATE_LOG=1): the mode scene's start gate (the screen after the controller choice): the movie's script method CanStart, then
# the readiness of the object at +0xa8. Which of the two holds the start back, at 60 and at 120 Hz (runtime/taiko/rate.c taiko_probe_gate).
PROBES[0x70001309d0] = _probe('taiko_probe_gate(c, 1)')  # tbz w0: CanStart's result
PROBES[0x70001309e8] = _probe('taiko_probe_gate(c, 2)')  # tbz w21: the +0xa8 object is ready
PROBES[0x70002b63d0] = _probe('taiko_probe_gate(c, 0)')  # cmp w8, #8: the scene state machine's state ([x20+0x24]) at each update


# Waits the game counts in UPDATES (found 2026-11-28 by comparing the same scripted run at 60 and 120 Hz, then by scanning the game for counters
# decremented or incremented by one per update and compared with a constant). At 120 Hz they ran in half the time: the mode's voice was cut and
# menus moved on early. Each is multiplied by taiko_rate_mul (1 at 60 Hz: nothing changes; 2 at 120).
#
# 1. The mode-select scene's countdown [x19+0xe0] (FUN_70002a2200: decrements by one per update). Every write of a constant (180, 120, 1) goes
#    through these stores; 1 means "on the next update" and stays 1.
STR_W8_X19_E0 = 0xb900e268
MODE_WAIT_STORES = (0x70002a23c4, 0x70002a29d8, 0x70002a29f8, 0x70002a2a18, 0x70002a2a6c, 0x70002a2a9c, 0x70002a2acc, 0x70002a2aec,
                    0x70002a2b04, 0x70002a2b34, 0x70002a311c, 0x70002a3184, 0x70002a31cc, 0x70002a31f8, 0x70002a3220, 0x70002a3238,
                    0x70002a325c)


def _mode_wait_store(gen, a):
    w = struct.unpack_from('<I', gen.nso.image, a - gen.base)[0]
    assert w == STR_W8_X19_E0, hex(w)
    return ('{ extern int taiko_rate_mul; uint32_t v_ = (uint32_t)c->x[8]; if (v_ > 1u) v_ *= (uint32_t)taiko_rate_mul; ST32(c->x[19] + 0xe0ull, v_); }'
            f'  /* {a:#x}: str w8, [x19, #0xe0] - a wait counted in updates, at the configured rate */')


for _a in MODE_WAIT_STORES:
    PATCHES[_a] = _mode_wait_store


# 2. Counters incremented once per update and compared with a constant: the limit is scaled. 'ge': the code goes on when count >= N, so
#    (N - 1) * mul + 1 keeps the same time; 'gt': when count > N, so (N + 1) * mul - 1. Address, N, kind.
UPDATE_LIMITS = (
    (0x70000d26f0, 89, 'gt'),   # mini-game: 90 updates (1.5 s)
    (0x70001404e0, 61, 'ge'),
    (0x7000161fd8, 181, 'ge'), (0x70001630f0, 181, 'ge'), (0x70001635c8, 181, 'ge'), (0x7000163968, 181, 'ge'), (0x7000163c4c, 181, 'ge'),
    (0x7000163c6c, 181, 'ge'), (0x7000164018, 181, 'ge'),
    (0x70001635f4, 301, 'ge'), (0x7000163994, 301, 'ge'),
    (0x7000163bb0, 61, 'ge'), (0x7000163c10, 61, 'ge'),
)


def _update_limit(n, kind):
    def f(gen, a):
        w = struct.unpack_from('<I', gen.nso.image, a - gen.base)[0]
        assert w == 0x7100001F | (n << 10) | (8 << 5), hex(w)  # cmp w8, #n
        limit = f'({n} - 1) * taiko_rate_mul + 1' if kind == 'ge' else f'({n} + 1) * taiko_rate_mul - 1'
        return ('{ extern int taiko_rate_mul; ' f'(void)(subs32(c, (uint32_t)c->x[8], (uint64_t)({limit}))); }}'
                f'  /* {a:#x}: cmp w8, #{n} - a wait counted in updates, at the configured rate */')
    return f


for _a, _n, _k in UPDATE_LIMITS:
    PATCHES[_a] = _update_limit(_n, _k)
PROBES[0x70001da204] = _probe('taiko_probe_gate(c, 3)')  # play scene: the end-of-song flags (x8 = [x19+0x70]: +0x560, +0x568, +0x569)

# 3. The same kind, found with a wider scan (the compare comes well after the increment). Address, N, kind, register of the cmp. kind 'ge' as
#    above; 'gt' also covers a compare of the value BEFORE the increment that goes on at pre >= N. The +0x4c counter (70001df32c) is left
#    out on purpose: it only counts when a button is detected, so it counts presses, not time.
MORE_UPDATE_LIMITS = (
    (0x70001db840, 89, 'gt', 9),    # the play scene's end: 90 updates from the song's end to the results (1.5 s)
    (0x700003b41c, 599, 'gt', 8),   # 600-update time limit
    (0x7000062ee0, 59, 'gt', 9),    # pre-increment value
    (0x7000062f00, 300, 'ge', 8),
    (0x700008e80c, 60, 'gt', 8),    # pre-increment value
    (0x700008e874, 60, 'gt', 8),    # pre-increment value
    (0x700003ee04, 600, 'ge', 4),
    (0x700003ee40, 60, 'ge', 8),
)


def _limit_reg(n, kind, reg):
    def f(gen, a):
        w = struct.unpack_from('<I', gen.nso.image, a - gen.base)[0]
        assert w == 0x7100001F | (n << 10) | (reg << 5), hex(w)  # cmp w<reg>, #n
        limit = f'({n} - 1) * taiko_rate_mul + 1' if kind == 'ge' else f'({n} + 1) * taiko_rate_mul - 1'
        return ('{ extern int taiko_rate_mul; ' f'(void)(subs32(c, (uint32_t)c->x[{reg}], (uint64_t)({limit}))); }}'
                f'  /* {a:#x}: cmp w{reg}, #{n} - a wait counted in updates, at the configured rate */')
    return f


for _a, _n, _k, _r in MORE_UPDATE_LIMITS:
    PATCHES[_a] = _limit_reg(_n, _k, _r)


# Their presets (a value written so that the wait is already over, or nearly): scaled the same way.
def _preset(word, base_reg, offset, value_reg=8):
    def f(gen, a):
        w = struct.unpack_from('<I', gen.nso.image, a - gen.base)[0]
        assert w == word, hex(w)
        return (f'{{ extern int taiko_rate_mul; ST32(c->x[{base_reg}] + {offset:#x}ull, (uint32_t)c->x[{value_reg}] * (uint32_t)taiko_rate_mul); }}'
                f'  /* {a:#x}: preset of a wait counted in updates, at the configured rate */')
    return f


for _a in (0x70001d92a0, 0x70001db8f4, 0x70001db944):  # str w8, [x19, #0x5c4] (90: the play scene's end wait skipped)
    PATCHES[_a] = _preset(0xb905c668, 19, 0x5c4)
PATCHES[0x700003b3fc] = _preset(0xb9007d28, 9, 0x7c)  # str w8, [x9, #0x7c] (w2 + 599)
PROBES[0x70001db83c] = _probe('taiko_probe_gate(c, 4)')  # play scene end: [x19+0x70]+0x564 and the counter [x19+0x5c4]
PROBES[0x700003c200] = _probe('taiko_probe_gate(c, 5)')  # a play-end condition is set (+0x53a): who set it (lr)
PROBES[0x700003c1e0] = _probe('taiko_probe_gate(c, 6)')  # a per-player step: who, which player (w1), when

# 4. The format that compares the value BEFORE the increment (ldr; add wB, wA, #1; cmp wA, #N; str; b.lt): goes on when pre >= N ('gt' formula).
#    The two 239s are the Don Katsu Fight's end: 4.00 s at 60 Hz from "TIME UP" to the results (2.66 s unpatched at 120 Hz). +0x4c (70001df2bc)
#    is left out: it may count button presses, not time.
for _a, _n in ((0x70000629ac, 29), (0x7000075b8c, 239), (0x7000097a08, 239), (0x700008ec9c, 60), (0x700009c1bc, 180), (0x700014dddc, 60),
               (0x70002a2948, 29), (0x70002a2cf8, 29)):
    PATCHES[_a] = _limit_reg(_n, 'gt', 8)


# The calibration screen (OFF by default: LARECOMP_TAIKO_CALIB=1; the user had left it out of the approved patches). Read from the code: a phase
# counter [0x7001358458] is (phase + 1) % 30 every UPDATE and the beat sounds when it wraps, so at 120 Hz the metronome beats twice as fast
# (4 a second); a hit is measured in updates around the beat (-10..20) and the average is multiplied by 16.6667 ms (0x7000107d44), so the saved
# value would be doubled too. With it on at 120 Hz: the period and the windows are doubled (taiko_calib_mul) and the ms per update halved.
def _calib(word, code):
    def f(gen, a):
        w = struct.unpack_from('<I', gen.nso.image, a - gen.base)[0]
        assert w == word, hex(w)
        return '{ extern int taiko_calib_mul; ' + code + f' }}  /* {a:#x}: calibration at the configured update rate (opt-in) */'
    return f


PATCHES[0x7000107e74] = _calib(0x1b0ba549, 'c->x[9] = (uint32_t)((int32_t)(uint32_t)c->x[9] % (30 * taiko_calib_mul));')  # msub: phase % 30
PATCHES[0x7000107ca0] = _calib(0x5100792a, 'c->x[10] = (uint32_t)((uint32_t)c->x[9] - (uint32_t)(30 * taiko_calib_mul));')  # sub w10, w9, #30
PATCHES[0x7000107ca4] = _calib(0x7100513f, '(void)(subs32(c, (uint32_t)c->x[9], (uint64_t)(21 * taiko_calib_mul - 1)));')  # cmp w9, #20
PATCHES[0x7000107cb0] = _calib(0x11002928, 'c->x[8] = (uint32_t)((uint32_t)c->x[9] + (uint32_t)(10 * taiko_calib_mul));')  # add w8, w9, #10
PATCHES[0x7000107cb4] = _calib(0x7100791f, '(void)(subs32(c, (uint32_t)c->x[8], (uint64_t)(30 * taiko_calib_mul)));')  # cmp w8, #30
PATCHES[0x7000107d44] = _calib(LDR_S1_X8_B34, 'uint64_t ea = c->x[8] + 0xb34ull; c->v[1] = LD32(ea); if (taiko_calib_mul != 1) { float f_; '
                                              'memcpy(&f_, &c->v[1], 4); f_ /= (float)taiko_calib_mul; __uint128_t r_ = 0; memcpy(&r_, &f_, 4); c->v[1] = r_; }')
PROBES[0x7000107e80] = _probe('taiko_probe_calib(c, 0)')  # the phase wrapped: the metronome beats (LARECOMP_GATE_LOG=1 logs when)
