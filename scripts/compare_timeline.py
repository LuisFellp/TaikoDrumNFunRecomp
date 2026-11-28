"""Compare the event trails (LARECOMP_CRUMBS) of the same scripted run at 60 and at 120 Hz.

    python -I scripts/compare_timeline.py <60hz.crumbs> <120hz.crumbs> [--min 0.5]

The two runs press the same buttons at the same wall-clock moments (the 120 Hz script's frame numbers are twice the 60 Hz ones). For every button
press, the files opened and sounds started after it (until the next press) are listed with their delay from the press. A wait the game counts in
updates is half as long at 120 Hz: events whose delay differs by more than --min seconds are printed, and a summary counts those near 0.5x.
"""
import argparse
import re


def load(path):
    presses, events = [], []
    for line in open(path, encoding='utf-8', errors='replace'):
        t, _, text = line.rstrip('\n').partition('\t')
        try:
            t = float(t)
        except ValueError:
            continue
        m = re.match(r'buttons (\S+) -> (\S+)', text)
        if m:
            if m.group(2) not in ('0', '0x0') and m.group(1) in ('0', '0x0'):
                presses.append((t, m.group(2)))
        elif text.startswith(('open ', 'sound decoder opened', 'mount ')):
            events.append((t, text))
    return presses, events


def segments(presses, events):
    out = []
    for i, (t0, b) in enumerate(presses):
        t1 = presses[i + 1][0] if i + 1 < len(presses) else float('inf')
        seen = {}
        for t, text in events:
            if t0 <= t < t1:
                k = seen.get(text, 0)
                seen[text] = k + 1
                out.append(((i, text, k), t - t0, b))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('a')
    ap.add_argument('b')
    ap.add_argument('--min', type=float, default=0.5)
    args = ap.parse_args()
    pa, ea = load(args.a)
    pb, eb = load(args.b)
    print(f'presses: {len(pa)} at 60 Hz, {len(pb)} at 120 Hz; events: {len(ea)} / {len(eb)}')
    for i, ((t60, b60), (t120, b120)) in enumerate(zip(pa, pb)):
        if b60 != b120:
            print(f'press {i}: buttons differ ({b60} / {b120})')
    db = {k: d for k, d, _ in segments(pb, eb)}
    shown = half = total = 0
    for key, d60, button in segments(pa, ea):
        d120 = db.get(key)
        if d120 is None:
            continue
        total += 1
        if d60 - d120 > args.min or d120 - d60 > args.min:
            shown += 1
            ratio = d120 / d60 if d60 > 0.05 else float('nan')
            half += 0.4 <= ratio <= 0.65
            print(f'press {key[0]:3d} ({button}) at {pa[key[0]][0]:7.2f} s: {key[1][:70]:70s} 60 Hz +{d60:6.2f} s   120 Hz +{d120:6.2f} s   x{ratio:.2f}')
    print(f'{total} events matched, {shown} differ by more than {args.min} s, {half} of those are near half (0.4x to 0.65x)')


if __name__ == '__main__':
    main()
