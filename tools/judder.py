#!/usr/bin/env python3
"""Judder metric for the frame generation's LARECOMP_JUDDER_LOG file ("time_ns frame position" per image shown).

Motion that is felt as smooth advances in step with the clock. For every image shown, `position` (in game frames) is
compared with a straight line through its two-second neighbourhood; the difference, in ms of motion, is the error.
Printed for what was shown and for what the game's own 60 images a second would have shown (each image held until the
next one: the same refreshes, no frame generation), so the two can be compared on the same run.

Usage: judder.py <log> [seconds per fit window, default 2]
"""
import sys


def fit_errors(pts, win):
    """pts: [(t_s, pos)]; returns the errors in ms, one per point, from a line fitted per window of `win` seconds."""
    errs = []
    i = 0
    while i < len(pts):
        j = i
        while j < len(pts) and pts[j][0] - pts[i][0] < win:
            j += 1
        seg = pts[i:j]
        if len(seg) >= 20:
            n = len(seg)
            mt = sum(p[0] for p in seg) / n
            mp = sum(p[1] for p in seg) / n
            sxx = sum((p[0] - mt) ** 2 for p in seg)
            if sxx > 0:
                a = sum((p[0] - mt) * (p[1] - mp) for p in seg) / sxx  # game frames per second
                if 59.0 < a < 61.0:  # (a window the game ran steadily in: not a load or a pause)
                    for t, p in seg:
                        errs.append((p - (mp + a * (t - mt))) / a * 1000.0)
        i = j
    return errs


def report(name, errs):
    if not errs:
        print(f"{name}: no steady windows")
        return
    a = sorted(abs(e) for e in errs)
    rms = (sum(e * e for e in errs) / len(errs)) ** 0.5
    print(f"{name}: rms {rms:.2f} ms, p95 {a[int(len(a) * 0.95)]:.2f} ms, p99 {a[int(len(a) * 0.99)]:.2f} ms, max {a[-1]:.2f} ms ({len(errs)} images)")


def main():
    path = sys.argv[1]
    win = float(sys.argv[2]) if len(sys.argv) > 2 else 2.0
    rows = []
    for ln in open(path):
        p = ln.split()
        if len(p) >= 3:
            rows.append((int(p[0]) / 1e9, int(p[1]), float(p[2])))
    if not rows:
        sys.exit("empty log")
    shown = [(t, f + off) for t, f, off in rows]
    held, cur = [], 0
    seen = -1
    for t, f, off in rows:
        if f != seen:  # (a frame's first row is its own image)
            seen, cur = f, f
        held.append((t, cur))
    report("shown (frame generation)", fit_errors(shown, win))
    # which images carry the error: the game's own (position 0, at the time they arrive) or the in-betweens
    own, seen = [], -1
    for t, f, off in rows:
        if f != seen:
            seen = f
            own.append((t, f + off))
    report("  game's own images only ", fit_errors(own, win * 4))
    report("held   (game frames only)", fit_errors(held, win))


main()
