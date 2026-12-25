#!/bin/bash
# Screenshots of the app in the simulator, on GitHub's Mac machines (or any Mac).
#   scripts/ci-shots.sh <NeuroPal.app> <output folder> <iphone|ipad>
# What to photograph is in scripts/shots.txt, one per line:
#   name | iphone,ipad | light,dark | text size | seconds to wait | launch arguments
# After the wait it goes on until two pictures in a row are the same, 20 s at most:
# these machines are slow, and a picture of a screen that is still loading is no use.
# Ends with a contact sheet: sheet-iphone.jpg or sheet-ipad.jpg
#
# One device per run: two simulators starting together on GitHub's machines take a
# quarter of an hour, and then one of them stops answering. For the same reason every
# call has a time limit: a simulator that hangs costs a picture, not the whole run.
set -uo pipefail
APP="$1"; OUT="$2"; WHICH="$3"; HERE="$(cd "$(dirname "$0")" && pwd)"
BUNDLE=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist") || exit 1
mkdir -p "$OUT"
. "$HERE/ci-sim.sh"
say "starting $WHICH $ID"
LIMIT=900 sim bootstatus "$ID" -b >/dev/null || exit 1
say "started"
sim status_bar "$ID" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 >/dev/null
LIMIT=180 sim install "$ID" "$APP" || { sleep 8; LIMIT=180 sim install "$ID" "$APP" || exit 1; }

# Small files are the start screen or a spinner on an empty page: a slow
# machine gets a minute to leave them, and one that stays empty is a failure.
shoot() {
  local file="$1" last="" now size try drawn=0
  for try in $(seq 1 24); do
    LIMIT=40 sim io "$ID" screenshot --type=png "$file" >/dev/null 2>&1
    size=$(stat -f%z "$file" 2>/dev/null || echo 0); now=$(md5 -q "$file" 2>/dev/null)
    [ "$size" -gt 90000 ] && drawn=$((drawn + 1))
    # The same twice, or something that keeps moving.
    [ "$drawn" -gt 0 ] && { [ "$now" = "$last" ] || [ "$drawn" -ge 7 ]; } && return 0
    last="$now"; sleep 1.5
  done
  say "$([ "$size" -gt 0 ] && echo "STILL EMPTY" || echo "NO PICTURE"): $file"; touch "$OUT/failed"
}

LAST_LOOK=""; LAST_SIZE=""
while IFS='|' read -r name devices looks size wait args; do
  name=$(echo "$name" | xargs); [ -z "$name" ] && continue; [ "${name:0:1}" = "#" ] && continue
  [[ ",$(echo "$devices" | tr -d ' ')," == *",$WHICH,"* ]] || continue
  size=$(echo "$size" | xargs); wait=$(echo "$wait" | xargs)
  for look in $(echo "$looks" | tr ',' ' '); do
    [ "$look" = "$LAST_LOOK" ] || { sim ui "$ID" appearance "$look"; LAST_LOOK="$look"; }
    [ "$size" = "$LAST_SIZE" ] || { sim ui "$ID" content_size "$size"; LAST_SIZE="$size"; }
    limit 20 xcrun simctl terminate "$ID" "$BUNDLE" 2>/dev/null
    # An app that can share an iPad's screen may not turn it (-NPLandscape), one that wants
    # the whole screen may: for these pictures, the last ones, the same app says that.
    if [ "$WHICH" = ipad ] && [ -z "${WHOLE:-}" ] && [[ "$args" == *NPLandscape* ]]; then
      plutil -replace UIRequiresFullScreen -bool YES "$APP/Info.plist"
      codesign --force --sign - --preserve-metadata=entitlements "$APP" 2>/dev/null
      LIMIT=180 sim install "$ID" "$APP"; WHOLE=1
    fi
    eval "set -- $args"
    # The first start after installing can take a while; one more try, then the next picture.
    LIMIT=120 sim launch "$ID" "$BUNDLE" "$@" >/dev/null || LIMIT=120 sim launch "$ID" "$BUNDLE" "$@" >/dev/null ||
      { say "NOT STARTED: $name $look"; touch "$OUT/failed"; continue; }
    sleep "$wait"
    shoot "$OUT/$WHICH-$name-$look.png"
    # Did it stay open? (No answer is not a no.)
    running=$(sim spawn "$ID" launchctl list 2>/dev/null)
    [ -z "$running" ] || [[ "$running" == *"$BUNDLE"* ]] || { say "CLOSED BY ITSELF: $name $look"; touch "$OUT/failed"; }
    say "$name $look"
  done
done < "$HERE/shots.txt"
limit 60 xcrun simctl shutdown "$ID" >/dev/null 2>&1

python3 -m pip install --quiet --break-system-packages pillow >/dev/null 2>&1 || python3 -m pip install --quiet pillow
python3 - "$OUT" <<'PY'
import glob, os, sys
from PIL import Image, ImageDraw
out = sys.argv[1]
for which, h, cols in (("iphone", 900, 6), ("ipad", 720, 4)):
    files = sorted(glob.glob(f"{out}/{which}-*.png"))
    if not files: continue
    ims = [(os.path.basename(f)[len(which) + 1:-4], Image.open(f).convert("RGB")) for f in files]
    ims = [(n, i.resize((round(i.width * h / i.height), h))) for n, i in ims]
    w = max(i.width for _, i in ims)
    rows = (len(ims) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * (w + 12), rows * (h + 28)), "#555")
    d = ImageDraw.Draw(sheet)
    for k, (n, i) in enumerate(ims):
        x, y = (k % cols) * (w + 12), (k // cols) * (h + 28)
        d.text((x + 6, y + 8), n, fill="white")
        sheet.paste(i, (x, y + 26))
    sheet.save(f"{out}/sheet-{which}.jpg", quality=72)
PY
ls -la "$OUT" | tail -40
[ ! -e "$OUT/failed" ] && ls "$OUT/$WHICH"-*.png >/dev/null
