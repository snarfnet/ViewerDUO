"""Looks through what the machine kept of an emulator that fell over for the small programs its pictures were drawn
with (shaders; they lie in its memory as text, each with a "void main") and prints those that take an entry out of a
list by a number that is only worked out while they run: `list[i]`, not `list[3]`. Such a number, never set, is what
the emulator's own drawing went astray on: it read far outside the list.

usage: core_shaders.py <what was kept: a core file>
"""
import hashlib, mmap, re, sys

# As far as letters go on from the beginning of a piece of memory.
LETTERS = re.compile(rb"[\x09\x0a\x0d\x20-\x7e]*")
REACH = 120_000
# name[ something that does not begin with a figure ]
PICKED = re.compile(r"\b([A-Za-z_]\w*)\s*\[\s*([A-Za-z_(][^\]\n]{0,60})\]")
# What stands before a name where a list is set up, not used: the kind of thing it holds.
SET_UP = re.compile(r"\b(?:float|int|uint|bool|[iub]?vec[234]|mat[234](?:x[234])?|half[234]?|float[234](?:x[234])?|highp|mediump|lowp)\s+$")


def shaders(path):
    """Every text with a "void main" in it, once, with the number of times it lies there."""
    found = {}
    with open(path, "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as m:
        at = m.find(b"void main")
        while at >= 0:
            # The whole text around it: back to the last thing that is no letter, and on to the next.
            start = at - LETTERS.match(m[max(0, at - REACH):at][::-1]).end()
            end = at + LETTERS.match(m[at:at + REACH]).end()
            text = m[start:end].decode("ascii", "replace")
            # The same text with other blanks, or with another first line about its version, is the same text.
            key = hashlib.md5(re.sub(r"\s+", "", re.sub(r"(?m)^\s*#.*$", "", text)).encode()).hexdigest()
            if key in found:
                found[key][1] += 1
            else:
                found[key] = [text, 1]
            at = m.find(b"void main", max(end, at + 9))
    return list(found.values())


def main():
    try:
        all_of_them = shaders(sys.argv[1])
    except (OSError, ValueError, IndexError) as problem:
        print(f"(its memory could not be read: {problem})")
        return
    picking = []
    for text, times in all_of_them:
        # A list set up with a named length is no entry taken: `float weights[COUNT];`
        picks = sorted({f"{m[1]}[{m[2].strip()}]" for m in PICKED.finditer(text) if not SET_UP.search(text[max(0, m.start() - 40):m.start()])})
        if picks:
            picking.append((text, times, picks))
    print(f"{len(all_of_them)} different shaders lay in its memory; {len(picking)} of them take an entry of a list by a number worked out as they run")
    # Those that take the most such entries first: a loop over a list is what is looked for.
    for n, (text, times, picks) in enumerate(sorted(picking, key=lambda x: -len(x[2]))[:14], 1):
        lines = [line.strip() for line in text.splitlines()]
        print(f"-- {n}: {len(text)} letters, {len(lines)} lines, there {times} times; takes: {', '.join(picks[:10])[:300]}")
        # The lists it is given, and then the lines that take from a list or go round in a loop.
        lists = [line for line in lines if re.match(r"(?:layout\s*\([^)]*\)\s*)?uniform\b.*\[", line)]
        taking = [line for line in lines if line not in lists and (PICKED.search(line) or re.search(r"\b(?:for|while)\s*\(", line))]
        for line in lists[:8] + taking[:18]:
            print("   " + line[:200])
        if len(lists) > 8 or len(taking) > 18:
            print(f"   ... ({len(lists)} lists and {len(taking)} such lines in all)")

main()
