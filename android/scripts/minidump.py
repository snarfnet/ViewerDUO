"""Says in a few lines what a crash report of the emulator holds: the signal, the thread, and where in which library
it happened. For the log of a CI run in which the emulator went away; nothing here is needed to build or test the app.

usage: minidump.py <file.dmp>
The file is a "minidump" as Crashpad writes it. Its parts are read by their places in the file; a part that is not
there, or not as expected, is left out, and nothing here ever fails the run.
"""
import struct, sys

SIGNALS = {4: "SIGILL", 6: "SIGABRT", 7: "SIGBUS", 8: "SIGFPE", 9: "SIGKILL", 11: "SIGSEGV", 13: "SIGPIPE", 15: "SIGTERM"}


def told(data):
    lines = []
    if data[:4] != b"MDMP":
        return ["not a crash report (it does not begin with MDMP)"]
    count, directory = struct.unpack_from("<II", data, 8)
    streams = {}
    for i in range(count):
        kind, size, at = struct.unpack_from("<III", data, directory + 12 * i)
        streams[kind] = (at, size)

    def text(at):
        """A name as the report keeps it: its length in bytes, then two bytes a letter."""
        length, = struct.unpack_from("<I", data, at)
        return data[at + 4:at + 4 + length].decode("utf-16-le", "replace")

    modules = []
    if 4 in streams:
        at = streams[4][0]
        number, = struct.unpack_from("<I", data, at)
        for i in range(number):
            base, size, _, _, name = struct.unpack_from("<QIIII", data, at + 4 + 108 * i)
            modules.append((base, size, text(name).rsplit("/", 1)[-1]))

    def where(address):
        for base, size, name in modules:
            if base <= address < base + size:
                return f"{name}+0x{address - base:x}"
        return None

    names = {}
    if 24 in streams:
        at = streams[24][0]
        number, = struct.unpack_from("<I", data, at)
        for i in range(number):
            thread, name = struct.unpack_from("<IQ", data, at + 4 + 12 * i)
            names[thread] = text(name)

    crashed = None
    if 6 in streams:
        at = streams[6][0]
        crashed, _, code, flags, _, address = struct.unpack_from("<IIIIQQ", data, at)
        context_size, context = struct.unpack_from("<II", data, at + 8 + 152)
        lines.append(f"signal {code} ({SIGNALS.get(code, '?')}), code {flags}, address 0x{address:x}"
                     + (f" in {where(address)}" if where(address) else "")
                     + f"; thread {crashed}" + (f' "{names[crashed]}"' if crashed in names else ""))
        if context_size >= 256:
            # The registers of a 64-bit Intel processor as the report keeps them: the stack at 152, the instruction at 248.
            rsp, = struct.unpack_from("<Q", data, context + 152)
            rip, = struct.unpack_from("<Q", data, context + 248)
            lines.append(f"at 0x{rip:x}" + (f" in {where(rip)}" if where(rip) else " (in no library the report names)"))
    else:
        lines.append("the report names no signal")

    if 3 in streams and crashed is not None:
        at = streams[3][0]
        number, = struct.unpack_from("<I", data, at)
        for i in range(number):
            thread, _, _, _, _, begins, size, stack = struct.unpack_from("<IIIIQQII", data, at + 4 + 48 * i)
            if thread != crashed:
                continue
            # No symbols here, so no proper list of calls: every word on the stack that points into a library is named,
            # which shows the libraries the thread was in, the innermost first.
            seen = []
            for j in range(0, min(size, 64 * 1024) - 7, 8):
                value, = struct.unpack_from("<Q", data, stack + j)
                place = where(value)
                if place and (not seen or seen[-1].split("+")[0] != place.split("+")[0] or len(seen) < 12):
                    seen.append(place)
                if len(seen) >= 28:
                    break
            lines.append("on its stack: " + ", ".join(seen))
    lines.append(f"{len(modules)} libraries, {len(names)} threads named")
    return lines


if __name__ == "__main__":
    try:
        for line in told(open(sys.argv[1], "rb").read()):
            print("   " + line)
    except Exception as problem:
        print(f"   the crash report could not be read: {problem!r}")
