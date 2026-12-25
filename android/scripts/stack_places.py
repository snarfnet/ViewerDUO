"""Reads what a debugger printed about a program that fell over (what struck it, its registers, its stack as rows of
numbers) and says where the numbers point: the file each lies in and how far into it. Of the stack only the numbers
that point into a program's instructions are shown: the places it would have gone back to, innermost first.

usage: stack_places.py <copy of /proc/PID/maps, taken while the program ran>  < what the debugger printed
"""
import re, sys

maps = []
try:
    for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
        m = re.match(r"([0-9a-f]+)-([0-9a-f]+) (\S+) ([0-9a-f]+) \S+ \S+\s*(.*)", line)
        if m:
            maps.append((int(m[1], 16), int(m[2], 16), m[3], int(m[4], 16), m[5].strip() or "(memory without a name)"))
except (OSError, IndexError) as e:
    print(f"(no map of its memory: {e})")


def place(a):
    """(where the address lies, whether instructions may be run there)"""
    for low, high, rights, offset, name in maps:
        if low <= a < high:
            return f"{name.rsplit('/', 1)[-1]} + 0x{a - low + offset:x}  [{rights}]", "x" in rights
    return "nowhere in its memory as it was mapped", False


stack = False
shown = 0
for line in sys.stdin:
    if line.startswith("==== its stack"):
        stack = True
        continue
    if not stack:
        m = re.match(r"(r[a-z0-9]+)\s+0x([0-9a-f]+)", line) or re.match(r"(\$3) = 0x([0-9a-f]+)", line)
        if m:
            name = "the address it could not use" if m[1] == "$3" else m[1]
            print(f"{name:>28}  0x{int(m[2], 16):x}  {place(int(m[2], 16))[0]}")
        continue
    m = re.match(r"0x([0-9a-f]+)[^:]*:\s+0x([0-9a-f]+)(?:\s+0x([0-9a-f]+))?", line)
    if not m:
        continue
    at = int(m[1], 16)
    for i, word in enumerate(w for w in (m[2], m[3]) if w):
        where, runs = place(int(word, 16))
        if runs and shown < 60:
            shown += 1
            print(f"{'stack at 0x%x' % (at + 8 * i):>28}  0x{int(word, 16):x}  {where}")
