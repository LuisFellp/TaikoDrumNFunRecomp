"""Order of the memory-map events in the event trails (bootstat_*.crumbs, written by taiko_boot_stat.ps1 -Crumbs).

    python scripts/analyze_vamm_order.py scripts/out/bootstat_60hz_base_vamm_*.crumbs

For each trail: when the game asked for the alias region (svcGetInfo 2 and 3) and the system resource size (16) - which is when the SDK's virtual
address memory manager starts - against when each shared memory was mapped and when the big physical maps happened. Hypothesis under test: the HID
shared memory is mapped by the SDK's older allocator before the manager is up, so the manager does not know about it and later maps over it.
"""
import re
import sys


def main(paths):
    for path in paths:
        ev = []
        for line in open(path, errors='replace'):
            t, _, text = line.rstrip('\n').partition('\t')
            try:
                ev.append((float(t), text))
            except ValueError:
                pass
        info = {}
        for t, text in ev:
            m = re.match(r'svcGetInfo type (\d+) id1 (\d+)', text)
            if m and m.group(1) in ('2', '3', '16') and m.group(1) not in info:
                info[m.group(1)] = t
        print(f'== {path.split("/")[-1]}  ({len(ev)} events)')
        print('   first svcGetInfo: alias addr %s, alias size %s, system resource size %s' % tuple(f'{info[k]:.3f}s' if k in info else 'never' for k in ('2', '3', '16')))
        for t, text in ev:
            if text.startswith('MapSharedMemory') or text.startswith('MapPhysicalMemory'):
                print(f'   {t:8.3f}s  {text}')


if __name__ == '__main__':
    main(sys.argv[1:])
