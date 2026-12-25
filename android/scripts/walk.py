"""Uses the app in the emulator as a reader would, and says what did not go as it should.

Opens the guide from a new shelf, turns a page with a tap, sets the time a page stays, lets the pages turn themselves
with the hand and without it, and looks whether the place and the choices are still there after the app was closed.

usage: walk.py <folder for pictures>      (exit code 1 if anything failed)
"""
import re, subprocess, sys, time
import xml.etree.ElementTree as ET

APP = "com.tokyonasu.viewerduo"
OUT = sys.argv[1] if len(sys.argv) > 1 else "."
failed = []
checks = 0


def adb(*args, binary=False, timeout=60):
    try:
        done = subprocess.run(["adb", *args], capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        print(f"      (no answer within {timeout}s: adb {' '.join(args)})", flush=True)
        return b"" if binary else ""
    return done.stdout if binary else done.stdout.decode("utf-8", "replace")


def snap(name):
    data = adb("exec-out", "screencap", "-p", binary=True)
    open(f"{OUT}/{name}.png", "wb").write(data)


def screen():
    """Everything on the screen that says what it is: a list of nodes with their attributes."""
    for attempt in range(3):
        adb("shell", "uiautomator", "dump", "/sdcard/window.xml", timeout=25)
        text = adb("exec-out", "cat", "/sdcard/window.xml", timeout=25)
        try:
            return [n.attrib for n in ET.fromstring(text).iter("node")]
        except ET.ParseError:
            time.sleep(1)
    return []


def centre(node):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", node["bounds"]))
    return (x1 + x2) // 2, (y1 + y2) // 2


def find(nodes, text=None, desc=None, starts=None):
    for n in nodes:
        if text is not None and n.get("text") == text:
            return n
        if desc is not None and n.get("content-desc") == desc:
            return n
        if starts is not None and n.get("content-desc", "").startswith(starts):
            return n
    return None


def tap(x, y):
    adb("shell", "input", "tap", str(x), str(y))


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


def wait_for_page(wanted, seconds):
    until = time.time() + seconds
    now = page()
    while now != wanted and time.time() < until:
        time.sleep(0.7)
        now = page()
    return now


def check(ok, what):
    global checks
    checks += 1
    print(("ok    " if ok else "FAILED") + "  " + what, flush=True)
    if not ok:
        failed.append(what)
        snap(f"walk_failed_{len(failed)}")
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
    adb("shell", "am", "start", "-n", f"{APP}/.MainActivity", "--es", "lang", "ja")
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
    snap(f"walk_stuck_{name}")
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
    moment: taken from under a running app and started again in the same breath, a start has stayed behind the
    picture the system shows while an app comes up."""
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    time.sleep(1)
    adb("shell", "am", "force-stop", APP)
    time.sleep(1)
    adb("shell", "pm", "clear", APP)
    time.sleep(3)


def soak(times):
    """The app from cold, again and again, and twice from nothing: it must come every time."""
    missing = 0
    for i in range(times):
        if i in (times // 3, 2 * times // 3):
            fresh()
        began = time.time()
        lacks = launch(25)
        print(f"      start {i + 1}: {lacks or 'there'} after {time.time() - began:.1f}s", flush=True)
        if lacks:
            missing += 1
            if missing <= 2:
                stuck(f"soak_{i + 1}")
    check(missing == 0, f"started {times} times from cold, the app came {times - missing} times")


def abrupt():
    """Not what a reader does, and not held against the app: its data is taken from under it while it is in front and
    it is started again in the same breath. Written down, with everything the system says, so that it is known."""
    for i in range(3):
        adb("shell", "pm", "clear", APP)
        began = time.time()
        lacks = launch(20)
        print(f"      taken from under the app, start {i + 1}: {lacks or 'there'} after {time.time() - began:.1f}s", flush=True)
        if lacks:
            stuck(f"abrupt_{i + 1}")
            return


def open_auto_panel(w, h):
    """The controls, then the sheet where pages are set going."""
    if find(screen(), desc="自動でめくる") is None:
        tap(w // 2, int(h * 0.42))
        time.sleep(1.2)
    return tap_on("the button for automatic turning", desc="自動でめくる")


def main():
    w, h = size()
    soak(12)
    fresh()
    if not check(start(), "the app starts"):
        return
    check(find(screen(), desc="Viewer DUO の使い方") is not None, "a new shelf has the guide on it")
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

    # The time a page stays: any length, by the second.
    if not open_auto_panel(w, h):
        return
    nodes = screen()
    check(find(nodes, text="20秒ごと") is not None, "the pace starts at 20 seconds")
    tap_on("longer", desc="長くする")
    check(find(screen(), text="25秒ごと") is not None, "longer: 25 seconds")
    tap_on("shorter", desc="短くする")
    tap_on("shorter", desc="短くする")
    check(find(screen(), text="19秒ごと") is not None, "shorter twice: 19 seconds")
    snap("walk_2_pace")

    # Five seconds a page, with the hand.
    hand = find(screen(), desc="手でめくる")
    check(hand is not None and hand.get("checked") == "true", "the hand is on to begin with")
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
    tap_on("the switch for the hand", desc="手でめくる")
    hand = find(screen(), desc="手でめくる")
    check(hand is not None and hand.get("checked") == "false", "the hand is switched off")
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
    if not check(start(), "the app starts again"):
        return
    if not tap_on("the card to go on reading", wait=7, text="続きから読む"):
        return
    check(page() == last, f"after closing the app the book opens at page {last} again")
    if not open_auto_panel(w, h):
        return
    nodes = screen()
    check(find(nodes, text="5秒ごと") is not None, "the pace of five seconds was kept")
    hand = find(nodes, desc="手でめくる")
    check(hand is not None and hand.get("checked") == "false", "and so was the hand switched off")
    snap("walk_7_kept")


try:
    main()
except Exception as problem:
    check(False, f"the walk went through without an error ({problem!r})")
try:
    # Last, when everything a reader does has been walked through.
    abrupt()
except Exception as problem:
    print(f"      (the rough treatment ended with {problem!r})")
print(f"WALK: {checks} checks, {len(failed)} failed")
sys.exit(1 if failed else 0)
