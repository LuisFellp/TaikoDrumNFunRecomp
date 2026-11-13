"""Symbolize the host frames of a crash log (run1.err): `lasrecomp+<rva>` through addr2line, and the guest
registers' return address through the sdk / main symbol tables.

    python tools/symcrash.py run1.err [build/lasrecomp.exe]
"""
import re
import subprocess
import sys

log = open(sys.argv[1], encoding='utf-8', errors='replace').read().split('\n')
exe = sys.argv[2] if len(sys.argv) > 2 else 'build/lasrecomp.exe'
IMAGE_BASE = 0x140000000
seen = {}


def sym(rva):
    if rva in seen:
        return seen[rva]
    out = subprocess.run(['addr2line', '-f', '-C', '-e', exe, hex(IMAGE_BASE + rva)], capture_output=True, text=True).stdout.split('\n')
    seen[rva] = f'{out[0]} {out[1].split("runtime/")[-1] if len(out) > 1 else ""}'.strip()
    return seen[rva]


for i, line in enumerate(log):
    m = re.search(r'\*\*\* exception (\w+) accessing (\w+)', line)
    if m:
        print(f'\n== line {i + 1}: {line.strip()}')
        for nxt in log[i + 1:i + 40]:
            if nxt.startswith('***') or nxt.startswith('[crash]'):
                break
            m2 = re.search(r'#(\d+)\s+\w+ lasrecomp\+([0-9a-f]+)', nxt)
            if m2:
                print(f'   #{m2.group(1)} {sym(int(m2.group(2), 16))}')
            elif 'host pc' in nxt or 'host lr' in nxt:
                print('   ' + nxt.strip())
for line in log:
    if line.startswith('guest:'):
        print('\n' + line)
