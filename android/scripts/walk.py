"""Uses the app in the emulator as a reader would, and says what did not go as it should.

The walk has four parts, each of which begins on a new reader's telephone and can be walked by itself:
  start    the app from cold, again and again: it must come every time
  reading  the settings at the shelf, with no book open; then the guide from a new shelf: pages turned by a tap and by
           a finger drawn across them, the time a page stays, pages that turn themselves with the hand and without
           it, place and choices kept after the app was closed
  files    books handed over by another app (a text in Shift_JIS, a PDF, pictures in archives), one of them taken
           down from the shelf again, and a file that is no book
  update   the build just made is put on over the one readers have (PUBLISHED_APK and NEW_APK say where the two
           are): the shelf with a book of the reader's own, the place in a book and the choices must still be there

usage: walk.py <folder for pictures> [part ...]      (no part: the first three)
exit code 1 if anything failed; 2 if the telephone stopped answering; 4 if something did not work while a notice of
the telephone itself lay over the app (its home screen not answering, say). Neither says anything about the app: the
part is broken off there, and whoever called has to walk it again on a telephone that is fit for it.
"""
import re, subprocess, sys, time
import xml.etree.ElementTree as ET

APP = "com.tokyonasu.viewerduo"
OUT = sys.argv[1] if len(sys.argv) > 1 else "."
# What the app is told at every start: the language the walk reads.
EXTRAS = ["--es", "lang", "ja"]
PARTS = sys.argv[2:] or ["start", "reading", "files"]
part = PARTS[0]
failed = []
checks = 0
told = set()
# How often a notice about another app was found lying over the screen, and how often up to the last check.
notices = 0
judged = 0


class Gone(Exception):
    """The telephone no longer answers. Nothing more can be asked of it, and nothing is waited for."""


class Covered(Exception):
    """Something did not work while a notice of the telephone itself lay over the app. A notice takes every touch
    meant for what lies under it, so nothing is known about the app from that."""


def answers():
    """The telephone answers a plain question. Asked three times: adb loses sight of an emulator for a moment now and
    then, and that is not the end of it."""
    for attempt in range(3):
        try:
            if b"ok" in subprocess.run(["adb", "shell", "echo", "ok"], capture_output=True, timeout=20).stdout:
                return True
        except subprocess.TimeoutExpired:
            pass
        time.sleep(4)
    return False


def adb(*args, binary=False, timeout=60):
    try:
        done = subprocess.run(["adb", *args], capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        print(f"      (no answer within {timeout}s: adb {' '.join(args)})", flush=True)
        if not answers():
            raise Gone(f"no answer to: adb {' '.join(args)}")
        return b"" if binary else ""
    if done.returncode != 0 and re.search(rb"no devices/emulators found|device '[^']*' not found|device offline|error: closed", done.stderr) and not answers():
        raise Gone(f"adb {' '.join(args)}: " + done.stderr.decode("utf-8", "replace").strip()[:160])
    return done.stdout if binary else done.stdout.decode("utf-8", "replace")


def snap(name):
    data = adb("exec-out", "screencap", "-p", binary=True)
    open(f"{OUT}/{name}.png", "wb").write(data)


def everything():
    """All that is on the screen, whoever shows it: a list of nodes with their attributes. None if the telephone
    could not say."""
    for attempt in range(3):
        if "dumped" not in adb("shell", "uiautomator", "dump", "/sdcard/window.xml", timeout=25):
            time.sleep(1)
            continue
        text = adb("exec-out", "cat", "/sdcard/window.xml", timeout=25)
        try:
            return [n.attrib for n in ET.fromstring(text).iter("node")]
        except ET.ParseError:
            time.sleep(1)
    return None


def not_answering(nodes):
    """The system's notice that some app is not answering, if it lies over the screen: (whose it is, its "Wait")."""
    notice = next((n for n in nodes if "isn't responding" in n.get("text", "")), None)
    if notice is None:
        return None
    return notice["text"], next((n for n in nodes if n.get("text") == "Wait"), None)


def screen():
    """Everything the app has on the screen that says what it is: a list of nodes with their attributes. What others
    show is left out: the launcher writes the app's name under its picture, and that is not the app.

    A notice that another app is not answering (the telephone's own home screen, in the first minutes of an emulator)
    lies over everything and is nobody's fault here: it is told to wait and the screen is read again. The same notice
    about this app is a failure, written down once."""
    global notices
    for attempt in range(4):
        nodes = everything()
        if nodes is None:
            return []
        notice = not_answering(nodes)
        if notice is None:
            return [n for n in nodes if n.get("package") == APP]
        whose, wait = notice
        if whose not in told:
            told.add(whose)
            if "Viewer DUO" in whose:
                check(False, "the app answers", f'the telephone says: "{whose}"')
            else:
                print(f'      (the telephone says: "{whose}". Not the app; told to wait.)', flush=True)
        if "Viewer DUO" not in whose:
            notices += 1
        if wait is not None:
            tap(*centre(wait))
        time.sleep(2)
    return []


def settle(seconds=150):
    """A telephone that has just been switched on is busy with itself, and its home screen may not answer for a while.
    Waits until the home screen is there and nothing lies over it, twice in a row."""
    global notices, judged
    began = time.time()
    nodes = []
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    calm = 0
    while calm < 2 and time.time() - began < seconds:
        time.sleep(3)
        nodes = everything() or []
        notice = not_answering(nodes)
        if notice is not None:
            calm = 0
            notices += 1
            if notice[1] is not None:
                tap(*centre(notice[1]))
            if notice[0] not in told:
                told.add(notice[0])
                print(f'      (the telephone says: "{notice[0]}"; told to wait)', flush=True)
            continue
        home = any("launcher" in n.get("package", "") for n in nodes)
        calm = calm + 1 if home else 0
        if not home:
            adb("shell", "input", "keyevent", "KEYCODE_HOME")
    load = adb("shell", "cat", "/proc/loadavg").split()
    print(f"      the telephone was ready after {time.time() - began:.0f}s" + ("" if calm >= 2 else " (its home screen never came)")
          + (f"; its load: {load[0]}" if load else ""), flush=True)
    if calm < 2:
        shown = sorted({n.get("package", "") for n in nodes} - {""})
        print(f"      at the end the screen was shown by: {', '.join(shown) or 'nobody that could be asked'}"
              + (f"; {notices} times a notice lay over it" if notices else ""), flush=True)
    # What lay over the home screen before the walk began is not held against what is tried from here on.
    judged = notices


def said(node):
    """What a thing on the screen says of itself, for the lines of a failure."""
    if node is None:
        return "not on the screen"
    return " ".join(f'{key}="{node[key]}"' for key in ("class", "content-desc", "text", "checkable", "checked", "selected", "enabled", "bounds") if node.get(key))


def box(node):
    return tuple(map(int, re.findall(r"\d+", node["bounds"])))


def switch(nodes, name):
    """The switch of this name: the thing that can be on or off and has the words that name it inside it. (The line
    with the words is the switch; the screen is told the words and the switch one by one.)"""
    for named in (n for n in nodes if name in (n.get("text"), n.get("content-desc"))):
        x, y = centre(named)
        around = [n for n in nodes if n.get("checkable") == "true" and box(n)[0] <= x <= box(n)[2] and box(n)[1] <= y <= box(n)[3]]
        if around:
            return around[0]
    return None


def looks_on(node):
    """The switch as a reader sees it, at the right end of its line: lit in the colour of the desk's brass when on,
    dark when off. None if the picture cannot be read here."""
    try:
        import io
        from PIL import Image
        picture = Image.open(io.BytesIO(adb("exec-out", "screencap", "-p", binary=True))).convert("RGB")
        x1, y1, x2, y2 = box(node)
        x1 = max(x1, x2 - (y2 - y1))
        dots = picture.crop((x1, y1, x2, y2)).tobytes()
        lit = sum(1 for i in range(0, len(dots), 3) if dots[i] > 150 and dots[i] - dots[i + 2] > 70)
        return lit > len(dots) / 3 * 0.12
    except Exception as problem:
        print(f"      (the picture of the switch could not be read: {problem!r})")
        return None


def hand_is(on, what):
    """The switch for the hand stands as it should: as the app tells it to those who cannot see, and as it looks."""
    nodes = screen()
    hand = switch(nodes, "手でめくる")
    told = hand is not None and (hand.get("checked") == "true") == on
    check(told, what, said(hand))
    if hand is not None:
        seen = looks_on(hand)
        if seen is not None:
            check(seen == on, "and it looks so: " + ("lit" if on else "dark"), "in the picture it is " + ("lit" if seen else "dark"))
    if not told:
        print("\n".join("      on the screen: " + said(n) for n in nodes if n.get("text") or n.get("content-desc") or n.get("checkable") == "true"), flush=True)


def centre(node):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", node["bounds"]))
    return (x1 + x2) // 2, (y1 + y2) // 2


def find(nodes, text=None, desc=None, starts=None, has=None):
    for n in nodes:
        if text is not None and n.get("text") == text:
            return n
        if has is not None and has in n.get("text", ""):
            return n
        if desc is not None and n.get("content-desc") == desc:
            return n
        if starts is not None and n.get("content-desc", "").startswith(starts):
            return n
    return None


def tap(x, y):
    adb("shell", "input", "tap", str(x), str(y))


def draw(w, h, a, b):
    """A finger drawn quickly across the page at half its height, from one place to another (parts of its width)."""
    adb("shell", "input", "swipe", str(int(w * a)), str(h // 2), str(int(w * b)), str(h // 2), "160")


def tap_on(what, wait=1.2, **how):
    """Taps the thing found; False (and a failure written down) if it is not on the screen."""
    node = None
    for attempt in range(3):
        node = find(screen(), **how)
        if node is not None:
            break
        time.sleep(1)
    if node is None:
        check(False, f"{what} is on the screen")
        return False
    tap(*centre(node))
    time.sleep(wait)
    return True


def page():
    """The page that is open, as the book itself says it: 0 if no book is open."""
    node = find(screen(), starts="本のページ")
    found = re.search(r"(\d+) / (\d+)", node["content-desc"]) if node else None
    return int(found.group(1)) if found else 0


def opened(at_least=1, seconds=25):
    """Waits until a book is open and has at least so many pages: the page it is at and how many it has, as the book
    says itself; what was last seen if that never came, (0, 0) for no book at all."""
    until = time.time() + seconds
    seen = (0, 0)
    while True:
        node = find(screen(), starts="本のページ")
        found = re.search(r"(\d+) / (\d+)", node["content-desc"]) if node else None
        seen = (int(found.group(1)), int(found.group(2))) if found else (0, 0)
        if seen[1] >= at_least or time.time() > until:
            return seen
        time.sleep(0.7)


def described():
    """What the open page says of itself to those who cannot see it; nothing if no book is open."""
    node = find(screen(), starts="本のページ")
    return node["content-desc"] if node else ""


def key(name):
    adb("shell", "input", "keyevent", name)


def wait_for_page(wanted, seconds):
    until = time.time() + seconds
    now = page()
    while now != wanted and time.time() < until:
        time.sleep(0.7)
        now = page()
    return now


def check(ok, what, seen=None):
    """One thing that must be so. [seen]: what was found instead, written down if it is not so.

    If it is not so and a notice of the telephone itself lay over the app since the last check, the walk ends here:
    the touches meant for the app went to the notice."""
    global checks, judged
    covered = notices != judged
    judged = notices
    if not ok and covered:
        print("void    " + what, flush=True)
        if seen:
            print("      seen: " + seen, flush=True)
        snap(f"walk_void_{part}")
        raise Covered(what)
    checks += 1
    print(("ok    " if ok else "FAILED") + "  " + what, flush=True)
    if not ok:
        if seen:
            print("      seen: " + seen, flush=True)
        failed.append(what)
        snap(f"walk_failed_{part}_{len(failed)}")
    return ok


def size():
    w, h = map(int, re.search(r"(\d+)x(\d+)", adb("shell", "wm", "size")).groups())
    return w, h


def ours(nodes):
    """Something of the app is on the screen: its shelf or an open book."""
    return find(nodes, text="Viewer DUO") is not None or find(nodes, starts="本のページ") is not None


def displayed():
    """The last time the system wrote down that the app's first picture was on the screen."""
    lines = [l for l in adb("logcat", "-d", "-s", "ActivityTaskManager:I").splitlines() if f"Displayed {APP}/" in l]
    return lines[-1] if lines else ""


def launch(seconds=30):
    """The app from cold. "" once the system has shown its first picture and its first screen is there; else what is
    missing. The system is asked first and the screen read only then: nothing looks into the app while it starts."""
    before = displayed()
    adb("shell", "am", "force-stop", APP)
    adb("shell", "am", "start", "-n", f"{APP}/.MainActivity", *EXTRAS)
    until = time.time() + seconds
    shown = False
    while not shown and time.time() < until:
        time.sleep(0.5)
        shown = displayed() != before
    until = max(until, time.time() + 8)
    there = False
    while not there and time.time() < until:
        there = ours(screen())
        if not there:
            time.sleep(1)
    if shown and there:
        return ""
    return ("its picture was never shown" if not shown else "its picture was shown") + (", its screen was made" if there else ", its screen was not made")


def stuck(name):
    """The app did not come: writes down everything that may say why."""
    snap(f"walk_stuck_{part}_{name}")
    pid = adb("shell", "pidof", APP).strip()
    print(f"---- the app did not come ({name}); its process: {pid or 'none'}")
    windows = adb("shell", "dumpsys", "window", "windows")
    keep = False
    for line in windows.splitlines():
        if re.match(r"\s*Window #\d+", line):
            keep = "viewerduo" in line or "Splash" in line
        if keep and re.search(r"Window #|mDrawState|mHasSurface|isOnScreen|isVisible|mViewVisibility|parentHidden|isReadyForDisplay|Surface: shown|mAnimatingExit|mRemoveOnExit|mAttrs|Requested w=|mFrame", line):
            print("   w  " + line.strip()[:230])
        elif re.search(r"mCurrentFocus|mFocusedApp|mFocusedWindow", line):
            print("   w  " + line.strip()[:230])
    keep = 0
    for line in adb("shell", "dumpsys", "activity", "activities").splitlines():
        if "Hist " in line and "viewerduo" in line:
            keep = 70
        if re.search(r"ResumedActivity|mFocusedApp|topResumed|mLastPausedActivity", line):
            print("   a  " + line.strip()[:230])
        elif keep > 0:
            keep -= 1
            if re.search(r"Hist |state=|isible|reportedDrawn|firstWindowDrawn|tarting|ransit|finishing|mAppStopped|idle=|mLaunch", line):
                print("   a  " + line.strip()[:230])
    shell = [l for l in adb("shell", "dumpsys", "activity", "service", "SystemUIService", "WMShell").splitlines() if re.search(r"ransition|tarting|plash", l)]
    print("\n".join("   s  " + l.strip()[:230] for l in shell[:40]))
    lines = adb("logcat", "-d", "-t", "6000").splitlines()
    wanted = r"viewerduo|WindowManager|ActivityTaskManager|ActivityManager|ransition|Splash|Starting|EGL|OpenGLRenderer|HWUI|Choreographer|gralloc|BLAST|AndroidRuntime|DEBUG|PackageManager"
    told = [l for l in lines if re.search(wanted, l) or (pid and f" {pid} " in l)]
    print("\n".join("   l  " + l[:250] for l in told[-170:]))
    if pid:
        # What the threads of the app are doing. Needs root, which this kind of emulator gives.
        adb("root")
        time.sleep(4)
        adb("wait-for-device", timeout=30)
        adb("shell", "kill", "-3", pid)
        time.sleep(5)
        newest = adb("shell", "ls -t /data/anr | head -1").strip()
        dump = adb("shell", "cat", f"/data/anr/{newest}").splitlines() if newest else []
        for thread in ('"main"', '"RenderThread"'):
            begins = next((i for i, l in enumerate(dump) if l.startswith(thread)), None)
            if begins is not None:
                print(f"---- {thread} in {newest}")
                print("\n".join("   t  " + l[:200] for l in dump[begins:begins + 42]))
    print("----", flush=True)


def start():
    """Starts the app; if it does not come, says so, looks why and tries again."""
    for attempt in range(3):
        missing = launch()
        if not missing:
            time.sleep(1.5)
            return True
        print(f"      the app did not come: {missing}", flush=True)
        stuck(f"start_{checks}_{attempt}")
    return False


def fresh():
    """A new reader's telephone, with nothing of the app left on it. The app is put away first and each step given a
    moment. Taken from under an app that is in front, its data leaves a task behind that the system is still clearing
    away; an app started in the same breath is killed with that task a tenth of a second later ("Destroy timeout of
    remove-task, attempt to kill Task", "Killing <the new process>: remove task", "failed to attach"), and the system's
    picture for a starting app stays on the screen for good. That is the system's doing, seen here one time in three,
    and no reader takes an app's data away while it is in front."""
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    time.sleep(1)
    adb("shell", "am", "force-stop", APP)
    time.sleep(1)
    adb("shell", "pm", "clear", APP)
    time.sleep(3)


def soak(times):
    """The app from cold, again and again, and three times from nothing: it must come every time."""
    missing = 0
    for i in range(times):
        if i in (0, times // 3, 2 * times // 3):
            fresh()
        began = time.time()
        lacks = launch(25)
        print(f"      start {i + 1}: {lacks or 'there'} after {time.time() - began:.1f}s", flush=True)
        if lacks:
            missing += 1
            if missing <= 2:
                stuck(f"soak_{i + 1}")
    check(missing == 0, f"started {times} times from cold, the app came {times - missing} times")


def tiny_pdf(count):
    """A PDF of so many pages, each with its number in large letters and a blue block."""
    objects = ["<< /Type /Catalog /Pages 2 0 R >>",
               f"<< /Type /Pages /Kids [{' '.join(f'{3 + i * 2} 0 R' for i in range(count))}] /Count {count} >>"]
    for i in range(count):
        drawn = f"BT /F1 64 Tf 60 470 Td (Page {i + 1}) Tj ET\n0.2 0.4 0.7 rg 60 120 300 220 re f"
        objects.append(f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 420 595] /Contents {4 + i * 2} 0 R "
                       "/Resources << /Font << /F1 << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >> >> >>")
        objects.append(f"<< /Length {len(drawn)} >>\nstream\n{drawn}\nendstream")
    out, places = b"%PDF-1.4\n", []
    for number, body in enumerate(objects, 1):
        places.append(len(out))
        out += f"{number} 0 obj\n{body}\nendobj\n".encode("latin-1")
    table = len(out)
    out += f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode() + b"".join(f"{at:010d} 00000 n \n".encode() for at in places)
    return out + f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\nstartxref\n{table}\n%%EOF\n".encode()


def hand_over(folder, name, kind):
    """Gives the app a file the way another app does: here is a file, show it. (The file is laid where the app can
    read it; from a real app it comes with leave to read it.)"""
    adb("push", f"{folder}/{name}", f"/data/local/tmp/{name}")
    adb("shell", "run-as", APP, "mkdir", "-p", "cache/handed")
    adb("shell", "run-as", APP, "cp", f"/data/local/tmp/{name}", f"cache/handed/{name}")
    if name not in adb("shell", "run-as", APP, "ls", "cache/handed"):
        adb("shell", f"cat /data/local/tmp/{name} | run-as {APP} sh -c 'cat > cache/handed/{name}'")
    print(f"      handed over: {adb('shell', 'run-as', APP, 'ls', '-l', f'cache/handed/{name}').strip() or 'the file could not be laid there'}", flush=True)
    began = adb("shell", "am", "start", "-a", "android.intent.action.VIEW", "-d", f"file:///data/data/{APP}/cache/handed/{name}", "-t", kind,
                "-n", f"{APP}/.MainActivity", *EXTRAS)
    print("      " + " / ".join(l.strip() for l in began.splitlines() if l.strip())[:200], flush=True)


def to_the_shelf():
    for attempt in range(4):
        if find(screen(), text="Viewer DUO") is not None:
            return True
        adb("shell", "input", "keyevent", "4")
        time.sleep(1.5)
    return False


def books_on_the_shelf():
    """How many books the shelf says it has; -1 if it does not say."""
    counted = re.search(r"(\d+)冊の本棚", " ".join(n.get("text", "") for n in screen()))
    return int(counted.group(1)) if counted else -1


def put_away_and_back(last):
    """The system puts an app that is not in front away when it needs the room. A reader who comes back finds the
    book open at the page it was at, not the shelf."""
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    before = ""
    for attempt in range(4):
        time.sleep(3)
        before = before or adb("shell", "pidof", APP).strip()
        adb("shell", "am", "kill", APP)
        time.sleep(1)
        if not adb("shell", "pidof", APP).strip():
            break
    else:
        check(False, "the system puts the app away when asked to", f"its process is still there: {before}")
        return
    adb("shell", "am", "start", "-n", f"{APP}/.MainActivity", *EXTRAS)
    at, count = opened(seconds=30)
    after = adb("shell", "pidof", APP).strip()
    check(at == last and after and after != before, f"put away by the system and come back to, the book lies open at page {last}",
          f"page {at} of {count}; the app's process before: {before or 'none'}, now: {after or 'none'}")
    time.sleep(1.5)
    snap("walk_7_back_again")


def photograph(held):
    """A photograph as a camera stores it: lying as the camera was held, with a note of which way is up (6: turn it
    to the right, 3: turn it round, 8: turn it to the left). Stood upright it has a blue frame, taller than wide, and
    a red mark in the corner at the top left."""
    import io
    from PIL import Image, ImageDraw
    upright = Image.new("RGB", (800, 1200), (250, 246, 236))
    pen = ImageDraw.Draw(upright)
    pen.rectangle([60, 60, 740, 1140], outline=(30, 60, 220), width=14)
    pen.rectangle([120, 120, 330, 330], fill=(220, 30, 30))
    stored = {6: upright.rotate(90, expand=True), 3: upright.rotate(180), 8: upright.rotate(-90, expand=True)}[held]
    note = Image.Exif()
    note[0x0112] = held
    kept = io.BytesIO()
    stored.save(kept, "JPEG", quality=90, exif=note.tobytes())
    return kept.getvalue()


def stands():
    """Whether the photograph on the screen stands upright, and what was seen of it. Nothing else on the screen is
    blue or red."""
    try:
        import io
        from PIL import Image
        picture = Image.open(io.BytesIO(adb("exec-out", "screencap", "-p", binary=True))).convert("RGB")
        small = picture.resize((picture.width // 4, picture.height // 4))
        w = small.size[0]
        dots = small.tobytes()
        blue, red = [], []
        for i in range(0, len(dots), 3):
            r, g, b = dots[i], dots[i + 1], dots[i + 2]
            if b > 140 and r < 110 and b - r > 80:
                blue.append(i // 3)
            elif r > 150 and g < 110 and b < 110:
                red.append(i // 3)
        if len(blue) < 40 or len(red) < 20:
            return False, f"{len(blue)} dots of its frame and {len(red)} of its mark were found"
        xs, ys = [n % w for n in blue], [n // w for n in blue]
        x1, x2, y1, y2 = min(xs), max(xs), min(ys), max(ys)
        across = (sum(n % w for n in red) / len(red) - x1) / max(1, x2 - x1)
        down = (sum(n // w for n in red) / len(red) - y1) / max(1, y2 - y1)
        return ((y2 - y1) > (x2 - x1) * 1.2 and across < 0.45 and down < 0.35,
                f"its frame is {x2 - x1} wide and {y2 - y1} high, its mark at {across:.2f} across and {down:.2f} down")
    except Exception as problem:
        return False, f"the picture of the screen could not be read: {problem!r}"


def handed_over(w, h):
    """Files from elsewhere: a text as Aozora Bunko offers them, a PDF, pictures in an archive, and one that is no book."""
    import io, tempfile, zipfile
    folder = tempfile.mkdtemp()
    rule = "-" * 55
    story = (f"走れメロス\r\n太宰治\r\n\r\n{rule}\r\n【テキスト中に現れる記号について】\r\n\r\n《》：ルビ\r\n（例）邪智暴虐《じゃちぼうぎゃく》\r\n{rule}\r\n\r\n"
             + "".join("　メロスは激怒した。必ず、かの邪智暴虐《じゃちぼうぎゃく》の王を除かなければならぬと決意した。メロスには政治がわからぬ。"
                       f"メロスは、村の牧人である。笛を吹き、羊と遊んで暮して来た。（その{n}）\r\n" for n in range(1, 15)))
    open(f"{folder}/hashire.txt", "wb").write(story.encode("cp932"))
    open(f"{folder}/two.pdf", "wb").write(tiny_pdf(2))
    comic = True
    try:
        from PIL import Image, ImageDraw

        def drawn(n):
            """A page of a picture book: the bar at its top is as many steps long as the page's number."""
            picture = Image.new("RGB", (800, 1200), (250, 246, 236))
            pen = ImageDraw.Draw(picture)
            pen.rectangle([60, 60, 740, 1140], outline=(40, 30, 20), width=8)
            pen.ellipse([250, 400, 550, 700], fill=(200 - 40 * n, 90, 50 * n))
            pen.rectangle([100, 100, 100 + 90 * n, 190], fill=(40, 30, 20))
            held = io.BytesIO()
            picture.save(held, "PNG")
            return held.getvalue()

        with zipfile.ZipFile(f"{folder}/three.cbz", "w") as archive:
            for n in range(1, 4):
                archive.writestr(f"{n:03d}.png", drawn(n))
        # A comic as a Japanese Windows packs it: a folder for each chapter, the names in Shift_JIS and nothing in the
        # archive that says so, the last page packed first. (Python writes such names as UTF-8 and says so; the
        # archive is therefore packed with stand-ins of the same length, which are then written over.)
        pages = [("第02話/002.png", 4), ("第02話/001.png", 3), ("第01話/002.png", 2), ("第01話/001.png", 1)]
        held, stand_ins = io.BytesIO(), []
        with zipfile.ZipFile(held, "w") as archive:
            for i, (name, n) in enumerate(pages):
                raw = name.encode("cp932")
                stand_in = (f"{i:04d}" + "_" * len(raw))[:len(raw)]
                stand_ins.append((stand_in.encode("ascii"), raw))
                archive.writestr(stand_in, drawn(n))
        packed = held.getvalue()
        for stand_in, raw in stand_ins:
            if packed.count(stand_in) != 2:
                raise ValueError("a stand-in for a name is not in the archive twice")
            packed = packed.replace(stand_in, raw)
        open(f"{folder}/mukashi.zip", "wb").write(packed)
        # Photographs straight from a camera: one taken with the telephone upright, one with it upside down, one with
        # it turned the other way. None of them is stored the way it is to be seen.
        with zipfile.ZipFile(f"{folder}/photographs.zip", "w") as archive:
            for n, held in enumerate((6, 3, 8), 1):
                archive.writestr(f"{n:03d}.jpg", photograph(held))
    except ImportError:
        comic = False
        print("      (no pictures can be made here: the archive of pictures is not tried)")

    if not check(to_the_shelf(), "back at the shelf"):
        return
    hand_over(folder, "hashire.txt", "text/plain")
    at, count = opened(at_least=2)
    check(at == 1 and count >= 2, "a text in Shift_JIS, handed over by another app, opens at its first page", f"page {at} of {count}")
    time.sleep(1.5)
    snap("walk_8_handed_text")
    tap(int(w * 0.06), h // 2)
    check(wait_for_page(2, 8) == 2, "it is read from right to left: a tap on the left edge turns to page 2")
    time.sleep(1.5)
    snap("walk_8_handed_text_2")
    draw(w, h, 0.58, 0.92)
    check(wait_for_page(3, 8) == 3, "a swipe to the right that begins on the right half goes on to page 3")
    draw(w, h, 0.42, 0.08)
    check(wait_for_page(2, 8) == 2, "and one to the left that begins on the left half goes back to page 2")
    to_the_shelf()
    nodes = screen()
    check(find(nodes, desc="走れメロス") is not None, "it stands on the shelf under the name in its first line",
          "on the shelf: " + ", ".join(n["content-desc"] for n in nodes if n.get("content-desc")))

    hand_over(folder, "two.pdf", "application/pdf")
    at, count = opened()
    check((at, count) == (1, 2), "a PDF of two pages opens with two pages", f"page {at} of {count}")
    time.sleep(1.5)
    snap("walk_9_handed_pdf")
    to_the_shelf()
    books = books_on_the_shelf()
    hand_over(folder, "two.pdf", "application/pdf")
    at, count = opened()
    to_the_shelf()
    check((at, count) == (1, 2) and books_on_the_shelf() == books, "handed over a second time, the same PDF opens and does not stand on the shelf twice",
          f"page {at} of {count}; books on the shelf before: {books}, now: {books_on_the_shelf()}")

    if comic:
        hand_over(folder, "three.cbz", "application/x-cbz")
        at, count = opened()
        check((at, count) == (1, 3), "an archive of three pictures opens with three pages", f"page {at} of {count}")
        time.sleep(1.5)
        snap("walk_10_handed_pictures")
        to_the_shelf()

        hand_over(folder, "mukashi.zip", "application/zip")
        at, count = opened()
        check((at, count) == (1, 4), "an archive packed on a Japanese Windows, its names in Shift_JIS, opens with its four pages", f"page {at} of {count}")
        time.sleep(1.5)
        snap("walk_11_handed_windows_archive")
        to_the_shelf()

        hand_over(folder, "photographs.zip", "application/zip")
        at, count = opened()
        check((at, count) == (1, 3), "an archive of three photographs opens with three pages", f"page {at} of {count}")
        for n, stored in enumerate(("lying on its left side", "upside down", "lying on its right side"), 1):
            if n > 1:
                key("KEYCODE_PAGE_DOWN")
                wait_for_page(n, 6)
            # The page has to have come to rest, and the hand that turned it to have gone.
            time.sleep(3)
            upright, seen = stands()
            at = page()
            check(at == n and upright, f"a photograph that is stored {stored} stands upright on page {n}", f"page {at}; {seen}")
            if n == 1:
                snap("walk_11b_handed_photographs")
        to_the_shelf()


def refused():
    """A file that is no book: the app says so in words, and the words go away."""
    import tempfile
    folder = tempfile.mkdtemp()
    open(f"{folder}/nothing.bin", "wb").write(bytes(range(256)) * 8)
    if not check(to_the_shelf(), "at the shelf"):
        return
    hand_over(folder, "nothing.bin", "application/octet-stream")
    time.sleep(4)
    nodes = screen()
    check(find(nodes, has="読めないファイルがありました") is not None, "a file that is no book is refused in words",
          "on the screen: " + " | ".join(n["text"] for n in nodes if n.get("text")))
    snap("walk_14_refused")
    adb("shell", "input", "keyevent", "4")
    time.sleep(1.5)
    nodes = screen()
    check(find(nodes, text="Viewer DUO") is not None and find(nodes, has="読めないファイル") is None, "and the words go away at the back key, the shelf stays")


def hold(node):
    """A finger held still on the thing."""
    x, y = centre(node)
    adb("shell", "input", "swipe", str(x), str(y), str(x), str(y), "900")
    time.sleep(1.2)


def taken_down():
    """A book is taken down from the shelf: held, asked about, kept at a no, gone at a yes, and still gone later."""
    name = "走れメロス"
    if not to_the_shelf():
        return
    nodes = screen()
    book = find(nodes, desc=name)
    if not check(book is not None, "the book that was handed over stands on the shelf"):
        return
    counted = re.search(r"(\d+)冊の本棚", " ".join(n.get("text", "") for n in nodes))
    count = int(counted.group(1)) if counted else 0
    hold(book)
    nodes = screen()
    check(find(nodes, has="本棚から下ろしますか") is not None, "held, the shelf asks whether to take it down",
          "on the screen: " + " | ".join(n["text"] for n in nodes if n.get("text")))
    snap("walk_12_take_down")
    tap_on("the answer to keep it", text="やめる")
    nodes = screen()
    check(find(nodes, desc=name) is not None and find(nodes, has="本棚から下ろしますか") is None, "kept, it stays where it is")
    book = find(nodes, desc=name)
    if book is None:
        return
    hold(book)
    if not tap_on("the answer to take it down", text="下ろす"):
        return
    nodes = screen()
    words = " ".join(n.get("text", "") for n in nodes)
    check(find(nodes, desc=name) is None and find(nodes, desc="Viewer DUO の使い方") is not None and f"{count - 1}冊の本棚" in words,
          f"taken down, it is gone and the other {count - 1} stay", "on the shelf: " + ", ".join(n["content-desc"] for n in nodes if n.get("content-desc")) + " | " + words[:80])
    if not check(start(), "the app starts once more"):
        return
    nodes = screen()
    check(find(nodes, desc=name) is None and f"{count - 1}冊の本棚" in " ".join(n.get("text", "") for n in nodes), "and it is still gone after the app was closed")
    snap("walk_13_shelf_after")


def memory(when):
    """What the app holds, as the system counts it: a book that was closed must not stay behind."""
    lines = adb("shell", "dumpsys", "meminfo", APP).splitlines()
    kept = [" ".join(l.split()) for l in lines if re.search(r"TOTAL PSS|Java Heap|Native Heap|Graphics|Views:|Activities:|AppContexts", l)]
    print(f"      what the app holds {when}: " + " | ".join(kept)[:420], flush=True)


def closer_look(w, h, at):
    """The page looked at closely. Here with the keys for larger and smaller; two fingers spread on the glass do the
    same. And what a finger does to a page that is enlarged."""
    key("KEYCODE_ZOOM_IN")
    time.sleep(1.5)
    words = described()
    check("拡大" in words, "the key for larger brings the page closer", words)
    snap("walk_1_closer")
    draw(w, h, 0.78, 0.3)
    time.sleep(1.5)
    words = described()
    check(f" {at} / " in words and "拡大" in words, "enlarged, a finger pushes the page about and does not turn it", words)
    snap("walk_1_closer_pushed")
    # The way back stands beside the number that says how close the page is, once the controls are out.
    tap(w // 2, int(h * 0.42))
    time.sleep(1.5)
    if tap_on("the button back to the whole page", wait=1.5, desc="ページ全体に戻す"):
        words = described()
        check(words != "" and "拡大" not in words, "its button shows the whole page again", words)
    key("KEYCODE_ZOOM_IN")
    key("KEYCODE_ZOOM_IN")
    time.sleep(1.5)
    words = described()
    check("拡大" in words, "closer twice", words)
    key("KEYCODE_ZOOM_OUT")
    key("KEYCODE_ZOOM_OUT")
    time.sleep(1.5)
    words = described()
    check(words != "" and "拡大" not in words, "and the key for smaller, twice, shows the whole page", words)
    draw(w, h, 0.78, 0.3)
    check(wait_for_page(at + 1, 6) == at + 1, "at its own size a finger turns the page again")
    draw(w, h, 0.22, 0.7)
    check(wait_for_page(at, 6) == at, "and back")


def keyboard(at):
    """With a keyboard: the key for a page down, and the arrow that points where the page before lies."""
    key("KEYCODE_PAGE_DOWN")
    now = wait_for_page(at + 1, 5)
    check(now == at + 1, "the key for a page down turns to the next page, at its first press", f"page {now}")
    if now == at:
        key("KEYCODE_PAGE_DOWN")
        check(wait_for_page(at + 1, 5) == at + 1, "at least at its second press")
    key("KEYCODE_DPAD_LEFT")
    check(wait_for_page(at, 5) == at, "and the arrow to the left turns back")


def volume_buttons(w, h, at):
    """The buttons for the volume turn the pages, for a reader who chose that, and only then."""
    key("KEYCODE_VOLUME_DOWN")
    # The telephone shows how loud it is now; that goes away by itself.
    time.sleep(4.5)
    check(page() == at, "the buttons for the volume are the telephone's own until the reader says otherwise", f"page {page()}")
    if find(screen(), desc="表示と設定") is None:
        tap(w // 2, int(h * 0.42))
        time.sleep(1.2)
    if not tap_on("the button for the look of the page", desc="表示と設定"):
        return
    # The switch stands further down than the sheet shows at first.
    for attempt in range(5):
        if find(screen(), text="音量ボタンでめくる") is not None:
            break
        adb("shell", "input", "swipe", str(int(w * 0.12)), str(int(h * 0.86)), str(int(w * 0.12)), str(int(h * 0.5)), "400")
        time.sleep(1.2)
    if not tap_on("the words beside the switch for the volume buttons", text="音量ボタンでめくる"):
        return
    chosen = switch(screen(), "音量ボタンでめくる")
    check(chosen is not None and chosen.get("checked") == "true", "a tap on the words switches it on", said(chosen))
    snap("walk_2_volume_buttons")
    key("4")
    time.sleep(1.2)
    key("KEYCODE_VOLUME_DOWN")
    check(wait_for_page(at + 1, 6) == at + 1, "chosen, the button for less volume turns to the next page")
    key("KEYCODE_VOLUME_UP")
    check(wait_for_page(at, 6) == at, "and the one for more turns back")


def sample_looks():
    """The sample of a page at the head of the shelf's settings, as a reader sees it: how light its paper is (0 to
    255) and how much of it differs from the paper, which is what is printed on it. None if it is not on the screen
    or the picture cannot be read here."""
    node = find(screen(), desc="見本")
    if node is None:
        return None
    try:
        import io
        from PIL import Image
        picture = Image.open(io.BytesIO(adb("exec-out", "screencap", "-p", binary=True))).convert("L")
        x1, y1, x2, y2 = box(node)
        counted = picture.crop((x1 + 10, y1 + 10, x2 - 10, y2 - 10)).histogram()
        paper = max(range(256), key=lambda light: counted[light])
        printed = sum(n for light, n in enumerate(counted) if abs(light - paper) > 70) / max(1, sum(counted))
        return paper, printed
    except Exception as problem:
        print(f"      (the picture of the sample could not be read: {problem!r})")
        return None


def draw_up(w, h):
    """Draws what lies in a sheet further up, by the words at its left edge: nothing there takes a finger for itself."""
    adb("shell", "input", "swipe", str(int(w * 0.12)), str(int(h * 0.86)), str(int(w * 0.12)), str(int(h * 0.5)), "400")
    time.sleep(1.2)


def shelf_settings(w, h):
    """What is chosen once for every book can be chosen at the shelf, with no book open: a reader does not have to
    open one to find it. A sample of a page shows what the choices make of it."""
    if not tap_on("the button for the settings, at the shelf", desc="設定"):
        return
    nodes = screen()
    check(find(nodes, text="設定") is not None, "the shelf brings up the settings, with no book open")
    check(find(nodes, desc="見本") is not None, "a sample of a page stands at their head", said(find(nodes, desc="見本")))
    seen = sample_looks()
    if seen is not None:
        check(seen[0] > 200 and seen[1] > 0.01, "the sample is printed on the cream paper a new reader has", f"paper {seen[0]} of 255, printed {seen[1]:.3f}")
    if tap_on("the night paper", wait=2.5, desc="夜間"):
        seen = sample_looks()
        if seen is not None:
            check(seen[0] < 90 and seen[1] > 0.01, "on night paper the sample is printed light on dark", f"paper {seen[0]} of 255, printed {seen[1]:.3f}")
        snap("walk_0_settings_night")
        tap_on("the cream paper", wait=2.5, desc="クリーム")
    check(find(screen(), text="17") is not None, "the letters stand at 17")
    tap_on("larger letters", desc="文字を大きく")
    check(find(screen(), text="18") is not None, "larger: 18")
    snap("walk_0_settings")
    tap_on("smaller letters", desc="文字を小さく")
    check(find(screen(), text="17") is not None, "and smaller again: 17")
    # The time a page stays is chosen further down than the sheet shows at first.
    for attempt in range(6):
        if find(screen(), desc="長くする") is not None:
            break
        draw_up(w, h)
    check(find(screen(), text="20秒ごと") is not None, "the time a page stays stands at 20 seconds")
    tap_on("longer", desc="長くする")
    check(find(screen(), text="25秒ごと") is not None, "longer: 25 seconds")
    snap("walk_0_settings_below")
    key("4")
    time.sleep(1.5)
    nodes = screen()
    check(find(nodes, text="設定") is None and find(nodes, desc="Viewer DUO の使い方") is not None, "the back button puts the settings away: the shelf again")
    # Which build is on the telephone is said in the word about the app: a reader who fetched a newer one can tell
    # that it went on.
    if tap_on("the button for the word about the app", desc="このアプリについて"):
        version = find(screen(), has="バージョン 0.1")
        check(version is not None, "the word about the app says which build this is")
        snap("walk_0_about")
        key("4")
        time.sleep(1.5)
        check(find(screen(), has="バージョン") is None, "and the back button puts it away")


def chosen_in_the_book(w, h):
    """What was chosen inside a book is what the settings at the shelf say: they are the same choices."""
    if not tap_on("the button for the settings, at the shelf", desc="設定"):
        return
    # The hand's switch is to be seen whole, with the line below it.
    for attempt in range(6):
        nodes = screen()
        if find(nodes, text="手でめくる") is not None and find(nodes, text="ページの厚み") is not None:
            break
        draw_up(w, h)
    hand_is(False, "the settings at the shelf say what was chosen in the book: the hand is off")
    for attempt in range(6):
        if find(screen(), desc="長くする") is not None:
            break
        draw_up(w, h)
    check(find(screen(), text="5秒ごと") is not None, "and the pages stay five seconds")
    snap("walk_6_settings")
    key("4")
    time.sleep(1.5)


def open_auto_panel(w, h):
    """The controls, then the sheet where pages are set going."""
    if find(screen(), desc="自動でめくる") is None:
        tap(w // 2, int(h * 0.42))
        time.sleep(1.2)
    return tap_on("the button for automatic turning", desc="自動でめくる")


def reading(w, h):
    fresh()
    if not check(start(), "the app starts"):
        return
    check(find(screen(), desc="Viewer DUO の使い方") is not None, "a new shelf has the guide on it")
    memory("at the shelf")
    shelf_settings(w, h)
    if not tap_on("the guide", wait=7, desc="Viewer DUO の使い方"):
        return
    check(page() == 1, "the guide opens at its first page")

    # A tap on the outer edge turns the page; the hand does it.
    tap(int(w * 0.94), h // 2)
    time.sleep(0.25)
    snap("walk_1_tap_turn")
    check(wait_for_page(2, 6) == 2, "a tap on the right edge turns to page 2")
    tap(int(w * 0.06), h // 2)
    check(wait_for_page(1, 6) == 1, "a tap on the left edge turns back to page 1")
    tap(int(w * 0.94), h // 2)
    check(wait_for_page(2, 6) == 2, "and forward again")

    # A finger drawn across the page turns it the way it goes, on whichever half it was set down: the thumb of the hand
    # that holds the telephone does not reach across.
    draw(w, h, 0.78, 0.3)
    check(wait_for_page(3, 6) == 3, "a swipe to the left turns to page 3")
    draw(w, h, 0.22, 0.7)
    check(wait_for_page(2, 6) == 2, "a swipe to the right turns back to page 2")
    draw(w, h, 0.42, 0.08)
    check(wait_for_page(3, 6) == 3, "a swipe to the left that begins on the left half turns to page 3 as well")
    draw(w, h, 0.58, 0.92)
    check(wait_for_page(2, 6) == 2, "and one to the right that begins on the right half turns back")

    closer_look(w, h, 2)
    keyboard(2)
    volume_buttons(w, h, 2)

    # The time a page stays: any length, by the second.
    if not open_auto_panel(w, h):
        return
    nodes = screen()
    check(find(nodes, text="25秒ごと") is not None, "the 25 seconds chosen at the shelf are the book's pace")
    tap_on("shorter", desc="短くする")
    check(find(screen(), text="20秒ごと") is not None, "shorter: 20 seconds")
    tap_on("longer", desc="長くする")
    check(find(screen(), text="25秒ごと") is not None, "longer: 25 seconds")
    tap_on("shorter", desc="短くする")
    tap_on("shorter", desc="短くする")
    check(find(screen(), text="19秒ごと") is not None, "shorter twice: 19 seconds")
    snap("walk_2_pace")

    # Five seconds a page, with the hand.
    hand_is(True, "the hand is on to begin with")
    if not tap_on("the chip for five seconds", wait=0, text="5秒"):
        return
    began = time.time()
    time.sleep(max(0, 5.0 - (time.time() - began)))
    for i in range(3):
        snap(f"walk_3_by_itself_{i}")
    check(wait_for_page(3, 12) == 3, "after five seconds the page turns by itself to 3")
    check(find(screen(), text="5秒ごと") is not None, "a small sign says the pages are turning")
    check(wait_for_page(4, 12) == 4, "and five seconds later to 4")
    tap_on("the sign's stop button", desc="自動めくりを止める")
    stopped = page()
    time.sleep(7)
    check(page() == stopped, "stopped, the page stays")

    # The same without the hand: only the hand goes, the pages still turn.
    if not open_auto_panel(w, h):
        return
    tap_on("the words beside the switch for the hand", text="手でめくる")
    hand_is(False, "a tap on the words switches the hand off")
    snap("walk_4_no_hand")
    if not tap_on("the chip for five seconds", wait=0, text="5秒"):
        return
    began = time.time()
    time.sleep(max(0, 5.0 - (time.time() - began)))
    for i in range(3):
        snap(f"walk_5_without_hand_{i}")
    check(wait_for_page(stopped + 1, 12) == stopped + 1, "without the hand the page still turns by itself")
    tap_on("the sign's stop button", desc="自動めくりを止める")
    last = page()

    # Back on the shelf the book is the one to go on with; closed and opened again, the place and the choices are kept.
    adb("shell", "input", "keyevent", "4")
    time.sleep(2)
    check(find(screen(), text="続きから読む") is not None, "the shelf offers to go on with the book")
    snap("walk_6_shelf")
    chosen_in_the_book(w, h)
    if not check(start(), "the app starts again"):
        return
    if not tap_on("the card to go on reading", wait=7, text="続きから読む"):
        return
    check(page() == last, f"after closing the app the book opens at page {last} again")
    if not open_auto_panel(w, h):
        return
    check(find(screen(), text="5秒ごと") is not None, "the pace of five seconds was kept")
    hand_is(False, "and so was the hand switched off")
    snap("walk_7_kept")
    memory("with the book open again")
    adb("shell", "input", "keyevent", "4")
    time.sleep(1)
    put_away_and_back(last)


def files(w, h):
    fresh()
    if not check(start(), "the app starts"):
        return
    memory("at the shelf")
    handed_over(w, h)
    memory("after five books were opened and closed")
    taken_down()
    refused()


def put_on(apk, over):
    """Puts an app on the telephone, over the one that is there or where there is none: "" if it went on, else what
    the telephone said to it."""
    try:
        done = subprocess.run(["adb", "install", *(["-r"] if over else []), apk], capture_output=True, timeout=240)
    except subprocess.TimeoutExpired:
        if not answers():
            raise Gone("no answer to: adb install")
        return "no answer within 240 s"
    words = (done.stdout + done.stderr).decode("utf-8", "replace")
    if "Success" in words:
        return ""
    if not answers():
        raise Gone("adb install: " + words.strip()[:160])
    return " / ".join(l.strip() for l in words.splitlines() if l.strip())[-300:] or "nothing"


def build_named():
    """Which build the app says it is, in the word about the app; "" if it does not say."""
    if not tap_on("the button for the word about the app", desc="このアプリについて"):
        return ""
    node = find(screen(), has="バージョン")
    key("4")
    time.sleep(1.5)
    return node["text"] if node else ""


def update(w, h):
    """A newer build is put on over the one readers have, as a reader does who fetches it from the public link. What
    was theirs must still be there: the shelf with a book of their own on it, the place in a book, what they chose.
    That is the whole point of signing every build with one key, and a build that cannot read what the one before it
    wrote down would take it away from them all the same."""
    import os, tempfile
    theirs, ours = os.environ.get("PUBLISHED_APK", ""), os.environ.get("NEW_APK", "")
    if not check(os.path.isfile(theirs) and os.path.isfile(ours), "both apps are at hand: the one readers have and the one just built", f"{theirs!r}, {ours!r}"):
        return
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    adb("shell", "am", "force-stop", APP)
    adb("uninstall", APP)
    answer = put_on(theirs, over=False)
    if not check(answer == "", "the app readers have goes on a telephone that has none", answer):
        return
    if not check(start(), "it starts"):
        return
    check(find(screen(), desc="Viewer DUO の使い方") is not None, "its shelf has the guide on it")
    was = build_named()
    print(f"      the app readers have says: {was or 'nothing about its build'}", flush=True)

    # A choice of the reader's. Made first: larger letters give the book other pages.
    if tap_on("the button for the settings, at the shelf", desc="設定"):
        tap_on("larger letters", desc="文字を大きく")
        check(find(screen(), text="18") is not None, "larger letters are chosen: 18")
        key("4")
        time.sleep(1.5)
    # A book of the reader's own. Nothing in it names it, so it goes by the name of its file.
    folder = tempfile.mkdtemp()
    own = "".join(f"　これは読む人が自分で入れた本の第{n}段落です。新しい版を入れたあとも、この本は本棚に残っていなければなりません。\r\n" for n in range(1, 40))
    open(f"{folder}/mybook.txt", "wb").write(own.encode("cp932"))
    hand_over(folder, "mybook.txt", "text/plain")
    at, count = opened(at_least=2)
    check(count >= 2, "a text of the reader's own opens in it", f"page {at} of {count}")
    to_the_shelf()
    nodes = screen()
    check(find(nodes, desc="mybook") is not None, "and stands on the shelf", "on the shelf: " + ", ".join(n["content-desc"] for n in nodes if n.get("content-desc")))
    # The guide, read as far as its third page.
    if not tap_on("the guide", wait=7, desc="Viewer DUO の使い方"):
        return
    for wanted in (2, 3):
        tap(int(w * 0.94), h // 2)
        wait_for_page(wanted, 12)
    left_at = page()
    check(left_at == 3, "the guide is read as far as page 3", f"page {left_at}")
    to_the_shelf()
    books = books_on_the_shelf()
    snap("walk_15_before_the_update")

    # The reader leaves the app, fetches the newer build and lets the telephone put it on.
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    time.sleep(2)
    answer = put_on(ours, over=True)
    if not check(answer == "", "the build just made goes on over it", answer):
        return
    if not check(start(), "and starts"):
        return
    now = build_named()
    made = os.environ.get("GITHUB_SHA", "")[:7]
    check(now != "" and made in now, "the word about the app names the build just made", f"before: {was or 'nothing'}; now: {now or 'nothing'}; made: {made or 'not said'}")
    nodes = screen()
    check(books >= 3 and books_on_the_shelf() == books, "the shelf has as many books as before", f"before: {books}, now: {books_on_the_shelf()}")
    check(find(nodes, desc="mybook") is not None, "the reader's own book still stands on it",
          "on the shelf: " + ", ".join(n["content-desc"] for n in nodes if n.get("content-desc")))
    snap("walk_15_after_the_update")
    if tap_on("the button for the settings, at the shelf", desc="設定"):
        check(find(screen(), text="18") is not None, "the letters chosen are still chosen: 18")
        key("4")
        time.sleep(1.5)
    # The place in the book: the page it was left at, or the one beside it should the newer build set a line otherwise.
    if tap_on("the card to go on reading", wait=7, text="続きから読む"):
        at, count = opened(at_least=3)
        check(abs(at - left_at) <= 1 and at > 1, f"the guide opens where it was left, at page {left_at}", f"page {at} of {count}")
        snap("walk_15_the_place_kept")
        to_the_shelf()
    if tap_on("the reader's own book", wait=7, desc="mybook"):
        at, count = opened(at_least=2)
        check(count >= 2, "and the reader's own book opens", f"page {at} of {count}")
        to_the_shelf()


def main():
    global part
    w, h = size()
    for part in PARTS:
        print(f"WALK: {part}", flush=True)
        settle()
        if part == "start":
            soak(12)
        elif part == "reading":
            reading(w, h)
        elif part == "files":
            files(w, h)
        elif part == "update":
            update(w, h)
        else:
            check(False, f"the walk has a part called {part}")


gone = covered = None
try:
    main()
except Gone as problem:
    gone = str(problem)
except Covered as problem:
    covered = str(problem)
except Exception as problem:
    try:
        check(False, f"the walk went through without an error ({problem!r})")
    except Gone as later:
        gone = str(later)
    except Covered as later:
        covered = str(later)
print(f"WALK: {' '.join(PARTS)}: {checks} checks, {len(failed)} failed", flush=True)
if gone:
    print(f"WALK: THE TELEPHONE STOPPED ANSWERING ({gone}). What came after was not looked at.", flush=True)
    sys.exit(2)
if covered:
    print(f"WALK: A NOTICE OF THE TELEPHONE ITSELF LAY OVER THE APP when this was tried: {covered}. That it did not work"
          " says nothing about the app; what came after was not looked at.", flush=True)
    sys.exit(4)
sys.exit(1 if failed else 0)
