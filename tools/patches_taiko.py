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
