"""Compare the scene state machine's state durations in seconds at 60 and 120 Hz (event trails of runs with LARECOMP_GATE_LOG=1).

    python -I scripts/compare_states.py <60hz.crumbs> <120hz.crumbs> [--min 0.25]

States are matched by (class vtable, from -> to, occurrence). A wait counted in updates takes half as long at 120 Hz.
"""
import argparse
import re


def load(path, hz):
    vt, out, count = {}, {}, {}
    pending = []
    for line in open(path, encoding='utf-8', errors='replace'):
        t, _, x = line.rstrip('\n').partition('\t')
        m = re.match(r'scene (\w+) state (-?\d+) -> (\d+) after (\d+) updates', x)
        if m:
            pending.append((float(t), m.group(1), int(m.group(2)), int(m.group(3)), int(m.group(4))))
            continue
        m = re.match(r'scene (\w+) vtable (\w+)', x)
        if m:
            vt[m.group(1)] = m.group(2)
            if pending and pending[-1][1] == m.group(1):
                t0, obj, a, b, n = pending.pop()
                key = (m.group(2), a, b)
                count[key] = count.get(key, 0) + 1
                out[key + (count[key],)] = (t0, n / hz)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('a')
    ap.add_argument('b')
    ap.add_argument('--min', type=float, default=0.25)
    args = ap.parse_args()
    a, b = load(args.a, 60), load(args.b, 120)
    n = 0
    for key, (t, d60) in sorted(a.items(), key=lambda kv: kv[1][0]):
        if key not in b or key[1] < 0:
            continue
        d120 = b[key][1]
        if abs(d60 - d120) > args.min:
            n += 1
            print(f't={t:7.1f}  class {key[0]}  state {key[1]} -> {key[2]} (#{key[3]}):  60 Hz {d60:7.2f} s   120 Hz {d120:7.2f} s   x{d120 / d60 if d60 else 0:.2f}')
    print(f'{len(set(a) & set(b))} transitions matched, {n} differ by more than {args.min} s')


if __name__ == '__main__':
    main()
