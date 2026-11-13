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
