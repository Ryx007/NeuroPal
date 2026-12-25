#!/usr/bin/env python3
"""The Android apps on an emulator, the way a person uses them: sign in, open a
paper and a book, turn pages, listen with the screen off, select words, turn the
phone, go offline, come back after the app was closed, land in another time zone.
Pictures of every step.

    android-try.py <expo|flutter> <app.apk> <output folder>

Needs a running emulator (adb), and scripts/qa/dev-api.cjs of neuropal-platform on
port 4400 of this machine: the trial build talks to http://10.0.2.2:4400.
A step that can't find what it looks for is written down with what was on the
screen instead, and the next one goes on."""
import glob
import hashlib
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from datetime import datetime
from zoneinfo import ZoneInfo

WHICH, APK, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
APP = {"expo": "io.neuropal.app", "flutter": "io.neuropal.flutter"}[WHICH]
EMAIL, PASSWORD = "ryx@example.com", "neuropal-dev-1"  # dev-api.cjs seeds them
os.makedirs(OUT, exist_ok=True)
faults, started = [], time.time()


def say(*words):
    print(f"{time.time() - started:6.0f}s", *words, flush=True)


# Half an hour is enough for all of it; what isn't done by then is a fault.
LIMIT = 1700


def adb(*args, wait=60, binary=False):
    try:
        r = subprocess.run(["adb", *args], capture_output=True, timeout=wait)
    except subprocess.TimeoutExpired:
        say("adb didn't answer:", *args)
        return b"" if binary else ""
    return r.stdout if binary else r.stdout.decode("utf-8", "replace")


def shell(command, wait=60):
    return adb("shell", command, wait=wait)


# What this script's own looking around and Android's window manager write.
NOISE = re.compile(r"AccessibilityNodeInfoDumper|WindowManager|AndroidRuntime\(.*(START com|Shutting down VM|boot image|lock profiling|main entry)|mark compact GC|ApkAssets|RemoteTransition")
OURS = re.compile(r"ReactNativeJS|flutter|AndroidRuntime|chromium|neuropal|DEBUG|ANR in|MediaSession|AudioService|ForegroundService", re.I)


def screen():
    """What a screen reader sees: [(words, (x, y), clickable)]. While something moves
    all the time (the lit word of the voice) Android may refuse: then once more."""
    for _ in range(4):
        raw = adb("exec-out", "uiautomator dump /dev/tty", wait=30)
        i, j = raw.find("<?xml"), raw.rfind("</hierarchy>")
        if i >= 0 and j > i:
            out, fields = [], 0
            for n in ET.fromstring(raw[i : j + 12]).iter("node"):
                b = [int(v) for v in re.findall(r"-?\d+", n.get("bounds", ""))]
                words = " ".join(filter(None, [n.get("content-desc"), n.get("text"), n.get("hint")])).strip()
                if n.get("class", "").endswith("EditText"):  # the dump leaves out a field's hint
                    fields += 1
                    words += f" (field {fields})"
                if words and len(b) == 4 and b[2] > b[0] and b[3] > b[1]:
                    out.append((words, ((b[0] + b[2]) // 2, (b[1] + b[3]) // 2), n.get("clickable") == "true"))
            return out
        time.sleep(1)
    say("  (Android wouldn't say what is on the screen:", raw.strip()[-120:] or "no answer", ")")
    return []


def shot(name):
    data = adb("exec-out", "screencap -p", binary=True)
    with open(f"{OUT}/{name}.png", "wb") as f:
        f.write(data)
    return hashlib.sha256(data).hexdigest()


def size_of(png):
    with open(png, "rb") as f:
        head = f.read(24)
    return int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")


def ok(what):
    say("✓", what)


def fault(what, seen=None):
    faults.append(what)
    say("✗", what)
    if seen is not None:
        say("  on the screen:", " | ".join(s[0][:40] for s in seen)[:600] or "(nothing a screen reader could say)")
    shot(f"fault-{len(faults):02d}")


stalls = [0]


def find(pattern, wait=12, need=True):
    end = time.time() + wait
    while True:
        seen = screen()
        stuck = next((s[0] for s in seen if "isn't responding" in s[0]), None)
        if stuck and stalls[0] < 12:
            # Mostly the emulator's own programs while it wakes up; the app itself is a fault.
            stalls[0] += 1
            say(f"  ({stuck})")
            if "NeuroPal" in stuck:
                fault(stuck)
            wait_button = next((s[1] for s in seen if s[0] == "Wait"), None)
            shell(f"input tap {wait_button[0]} {wait_button[1]}" if wait_button else "input keyevent 4")
            time.sleep(5)
            if "NeuroPal" not in stuck:
                start()
                time.sleep(3)
            if time.time() < end + 60:
                continue
        hits = [s for s in seen if re.search(pattern, s[0], re.I)]
        if hits:
            best = [h for h in hits if re.fullmatch(pattern, h[0], re.I)] or hits
            return next((h for h in best if h[2]), best[0])
        if time.time() > end:
            break
        time.sleep(0.7)
    if need:
        fault(f"not on the screen: {pattern}", seen)
    return None


def tap(pattern, wait=12, need=True):
    hit = find(pattern, wait, need)
    if hit:
        shell(f"input tap {hit[1][0]} {hit[1][1]}")
        time.sleep(0.8)
    return hit


def scroll_to(pattern, times=6):
    """A card further down in a list."""
    for i in range(times):
        hit = find(pattern, 6 if i == 0 else 1.5, need=False)
        if hit and H * 0.12 < hit[1][1] < H * 0.86:
            return hit
        shell(f"input swipe {W // 2} {int(H * 0.72)} {W // 2} {int(H * 0.38)} 350")
        time.sleep(0.8)
    return find(pattern, 1)


def open_card(pattern):
    hit = scroll_to(pattern)
    if hit:
        shell(f"input tap {hit[1][0]} {hit[1][1]}")
        time.sleep(0.8)
    return hit


def turn_phone(quarter):
    """0 upright, 1 lying. Says when the display doesn't follow."""
    shell(f"settings put system user_rotation {quarter}; wm user-rotation lock {quarter}")
    time.sleep(4)
    m = re.search(r"SurfaceOrientation: (\d)|mCurrentOrientation=(\d)|orientation=(\d)", shell("dumpsys input"))
    return int(next((g for g in m.groups() if g), -1)) if m else -1


def type_in(pattern, words):
    if tap(pattern):
        shell(f"input text '{words}'")
        time.sleep(0.4)


def size():
    m = re.findall(r"(\d+)x(\d+)", shell("wm size"))
    return tuple(int(v) for v in m[-1]) if m else (1080, 2400)


W, H = size()


def swipe_next():
    shell(f"input swipe {int(W * 0.82)} {H // 2} {int(W * 0.16)} {H // 2} 140")
    time.sleep(1)


def centre():
    shell(f"input tap {W // 2} {H // 2}")
    time.sleep(1)


def back():
    shell("input keyevent 4")
    time.sleep(1)


def start():
    shell(f"monkey -p {APP} -c android.intent.category.LAUNCHER 1")


def playing():
    """Does a media session of the app play, and does a service keep it alive?"""
    media = shell("dumpsys media_session")
    part = media[media.find(APP) :][:2500] if APP in media else ""
    return bool(re.search(r"state=(?:PLAYING|3\b)", part)), "isForeground=true" in shell(f"dumpsys activity services {APP}")


ALARM = re.compile(rf"Alarm\{{\w+ type \d+ origWhen (\d+) whenElapsed -?\d+ {re.escape(APP)}\}}(.*?)(?=Alarm\{{|\Z)", re.S)


def alarm_times(zone, dump=None):
    """When the app's alarms ring, by a clock in that time zone: ["08:15", …]."""
    text = shell("dumpsys alarm")
    if dump:
        with open(f"{OUT}/{dump}.txt", "w", encoding="utf-8") as f:
            f.write("\n".join(m.group(0)[:600] for m in ALARM.finditer(text)))
    moments = [int(ms) for ms, about in ALARM.findall(text) if "notifications" in about[:300]]
    return sorted({datetime.fromtimestamp(ms / 1000, ZoneInfo(zone)).strftime("%H:%M") for ms in moments})


def step(name):
    def run(fn):
        if time.time() - started > LIMIT:
            return fault(f"no time left for: {name}")
        say(f"— {name}")
        try:
            fn()
        except Exception as e:  # the next step still counts
            fault(f"{name}: {type(e).__name__} {e}")

    return run


# No dialogs about programs that don't respond: while the emulator wakes up they are
# about its own ones, and they lie over the app. The log still has the app's.
shell("settings put global hide_error_dialogs 1")
# No animations: the apps take that as "less motion", and the dump waits for a still screen.
shell("settings put global window_animation_scale 0; settings put global transition_animation_scale 0; settings put global animator_duration_scale 0")
shell("settings put system screen_off_timeout 1800000; settings put system accelerometer_rotation 0; settings put system user_rotation 0")
say(adb("install", "-r", "-g", APK, wait=300).strip() or "the install gave no answer")
time.sleep(25)  # the emulator is busy with itself after starting
adb("logcat", "-c")
raw_log = open(f"{OUT}/logcat.txt", "wb")
logcat = subprocess.Popen(["adb", "logcat", "-v", "time"], stdout=raw_log, stderr=subprocess.DEVNULL)
start()


def sign_in():
    first = find(r"sign in.*|skip the first steps", 60)
    if first and re.match("skip", first[0], re.I):
        shot("00-first-steps")
        tap(r"skip the first steps")
    if not find(r"sign in.*", 20):
        return
    shot("01-signin")
    type_in(r"email.*|.*\(field 1\)", EMAIL)
    type_in(r"password.*|.*\(field 2\)", PASSWORD)
    shell("input keyevent 66")
    time.sleep(2)
    if find(r"password.*", 1, need=False):
        tap(r"sign in", need=False)
    tap(r"skip the first steps|skip|not now|later", 8, need=False)
    if find(r"(library|home)\b.*", 25):
        ok("signed in")
    shot("02-home")


step("sign in")(sign_in)


@step("library")
def _():
    if find(r".*\(field 2\)", 2, need=False):  # a slow start: once more
        sign_in()
    if not find(r"library\b.*", 4, need=False):
        tap(r"open navigation", 3, need=False)
    tap(r"library\b.*")
    find(r"(add|add a document)\b.*", 25)
    time.sleep(3)
    shot("03-library")


@step("a paper: pages turn, the bars come and go")
def _():
    if not open_card(r"twelve pages.*"):
        return
    time.sleep(7)
    first = shot("04-paper")
    swipe_next()
    second = shot("05-paper-next")
    ok("a swipe turns the page") if first != second else fault("a swipe didn't turn the page")
    centre()
    shot("06-paper-bars")
    seen = screen()
    if any(re.search(r"contents|display|search|bookmark", s[0], re.I) for s in seen):
        ok("the bars are there")
    else:
        fault("no bars after a tap", seen)


@step("listening, also with the screen off")
def _():
    if not tap(r"(listen|read aloud|play)\b.*"):
        return
    time.sleep(5)
    shot("07-listening")
    play, service = playing()
    for _ in range(5):  # the first voice of a phone takes its time
        if play and service:
            break
        time.sleep(2)
        play, service = playing()
    ok("it plays, as a service") if play and service else fault(f"playing: {play}, foreground service: {service}")
    shell("input keyevent 223")
    time.sleep(50)
    play, service = playing()
    ok("still reading after 50 s with the screen off") if play else fault("the voice stopped with the screen off")
    shell("input keyevent 224; wm dismiss-keyguard")
    time.sleep(3)
    shot("08-after-dark")
    tap(r"pause.*", 5, need=False)


def bars_there(wait=1):
    return find(r"^(contents|search in|display|text and light)\b.*", wait, need=False)


@step("words: select, mark")
def _():
    heights = (0.4, 0.34, 0.46, 0.28)  # the first may be between two paragraphs, or beside an equation
    for y in heights:
        if bars_there():  # out of the controls first: they lie over the page
            centre()
        shell(f"input swipe {W // 2} {int(H * y)} {W // 2} {int(H * y)} 900")
        time.sleep(1.5)
        if find(r".*yellow.*", 3, need=y == heights[-1]):
            break
    shot("09-selected")
    if tap(r".*yellow.*", 5, need=False):
        time.sleep(1)
        shot("10-marked")
        ok("a word is highlighted")


@step("panels")
def _():
    centre()  # whatever is still selected
    for label, name in ((r"contents.*", "11-contents"), (r"display.*|text and light.*", "12-display"), (r"search.*", "13-search")):
        if not find(label, 3, need=False):
            centre()
        if tap(label, 6):
            time.sleep(1.2)
            shot(name)
            back()


@step("the phone lying down")
def _():
    now = turn_phone(1)
    shot("14-lying")
    seen = size_of(f"{OUT}/14-lying.png")
    ok("the app turns with the phone") if seen[0] > seen[1] else fault(f"the app stays upright (the display says {now})")
    turn_phone(0)
    shot("15-upright-again")


@step("Back leads to the library, then a book")
def _():
    for k in range(5):  # what is open over the page first, then the page itself
        if find(r"^library\b.*", 2, need=False):  # the tabs are there again
            break
        say("  Back, from:", " | ".join(s[0][:24] for s in screen())[:200])
        back()
        shot(f"15-back-{k + 1}")
    tap(r"^library\b.*")
    if open_card(r"the long crossing.*"):
        time.sleep(6)
        first = shot("16-book")
        swipe_next()
        second = shot("17-book-next")
        ok("the book turns, too") if first != second else fault("the book's page didn't turn")
        swipe_next()
        shot("18-book-third")


@step("closed and opened again: the same place")
def _():
    time.sleep(3)
    shell(f"am force-stop {APP}")
    time.sleep(1)
    start()
    if find(r"(library|home)\b.*", 40):
        ok("still signed in")
    time.sleep(3)
    shot("19-home-again")
    tap(r"library\b.*")
    if open_card(r"the long crossing.*"):
        time.sleep(6)
        shot("20-book-place")


@step("offline")
def _():
    shell("svc wifi disable; svc data disable")
    time.sleep(4)
    shell(f"am force-stop {APP}")
    start()
    find(r"(library|home)\b.*", 40)
    tap(r"library\b.*", need=False)
    time.sleep(3)
    shot("21-library-offline")
    if open_card(r"the long crossing.*"):
        time.sleep(6)
        shot("22-book-offline")
    shell("svc wifi enable; svc data enable")
    for _ in range(3):
        back()
    start()


@step("the other screens")
def _():
    for label, name in ((r"pal\b.*", "23-pal"), (r"settings\b.*", "24-settings"), (r"calm\b.*", "25-calm")):
        if tap(label, 15):
            time.sleep(2)
            shot(name)


@step("another time zone, with the app closed: alarms ring by the clock of the new place")
def _():
    if WHICH != "expo":  # the Flutter app has no alarms
        return
    home = shell("getprop persist.sys.timezone").strip() or "GMT"
    away = "Asia/Kolkata"
    before = alarm_times(home, "alarms-before")
    if not before:
        return fault("no alarms are set, though the day has anchors")
    shell("input keyevent 3")  # to the home screen, then ended the way Android ends an app it needs the memory of
    for _ in range(6):
        time.sleep(3)
        shell(f"am kill {APP}")
        if not shell(f"pidof {APP}").strip():
            break
    else:
        say("  (the app is still running)")
    try:
        shell(f"cmd alarm set-timezone {away}")
        end, after = time.time() + 40, []
        while after != before and time.time() < end:
            time.sleep(3)
            after = alarm_times(away, "alarms-after")
        ok(f"alarms at {', '.join(before)}, there as here") if after == before else fault(f"alarms at {before} ring at {after} after a flight")
        start()
        find(r"home\b.*", 40)
        time.sleep(4)
        shot("26-another-time-zone")
        opened = alarm_times(away)
        if opened != before:
            fault(f"once the app is open they ring at {opened}")
    finally:
        shell(f"cmd alarm set-timezone {home}")


logcat.terminate()
raw_log.close()
with open(f"{OUT}/logcat.txt", encoding="utf-8", errors="replace") as f:
    ours = [line.rstrip() for line in f if OURS.search(line) and not NOISE.search(line)]
os.remove(f"{OUT}/logcat.txt")
with open(f"{OUT}/log.txt", "w", encoding="utf-8") as f:
    f.write("\n".join(ours)[-3_000_000:])
BAD = re.compile(rf"E/AndroidRuntime.*FATAL EXCEPTION|E/ReactNativeJS|E/flutter|ANR in {re.escape(APP)}")
for bad in [line for line in ours if BAD.search(line)][:12]:
    faults.append(bad[:200])
    say("✗", bad[:300])

try:
    from PIL import Image, ImageDraw

    ims = [(os.path.basename(p)[:-4], Image.open(p).convert("RGB")) for p in sorted(glob.glob(f"{OUT}/*.png")) if os.path.getsize(p) > 1000]
    h, cols = 760, 8
    up = max((round(i.width * h / i.height) for _, i in ims if i.height > i.width), default=360)
    ims = [(n, i.resize((round(i.width * h / i.height), h) if i.height > i.width else (up, round(i.height * up / i.width)))) for n, i in ims]
    sheet = Image.new("RGB", (cols * (up + 10), -(-len(ims) // cols) * (h + 24)), "#555")
    d = ImageDraw.Draw(sheet)
    for k, (n, i) in enumerate(ims):
        x, y = k % cols * (up + 10), k // cols * (h + 24)
        d.text((x + 4, y + 6), n, fill="white")
        sheet.paste(i, (x, y + 22))
    sheet.save(f"{OUT}/sheet.jpg", quality=78)
except Exception as e:  # the pictures themselves are there
    say("no contact sheet:", e)

say(f"{len(faults)} faults" if faults else "everything worked")
sys.exit(1 if faults else 0)
