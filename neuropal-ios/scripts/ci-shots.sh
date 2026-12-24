#!/bin/bash
# Screenshots of the app in the simulator, on GitHub's Mac machines (or any Mac).
#   scripts/ci-shots.sh <NeuroPal.app> <output folder>
# What to photograph is in scripts/shots.txt, one per line:
#   name | iphone,ipad | light,dark | text size | seconds to wait | launch arguments
# Ends with one contact sheet per device: sheet-iphone.jpg, sheet-ipad.jpg
set -euo pipefail
APP="$1"; OUT="$2"; HERE="$(cd "$(dirname "$0")" && pwd)"
BUNDLE=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist")
mkdir -p "$OUT"

# The newest runtime there is, a small phone (like the owner's 12 mini) and an iPad.
pick() { # name pattern → a device's id, made if there is none
  local id type runtime
  id=$(xcrun simctl list devices available -j | /usr/bin/python3 -c '
import json,re,sys
best=None
for rt,ds in json.load(sys.stdin)["devices"].items():
    m=re.search(r"iOS-(\d+)-(\d+)",rt)
    if not m: continue
    for d in ds:
        if re.search(sys.argv[1],d["name"]): best=max(best or ((0,0),""),((int(m[1]),int(m[2])),d["udid"]))
print(best[1] if best else "")' "$1")
  if [ -z "$id" ]; then
    runtime=$(xcrun simctl list runtimes -j | /usr/bin/python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x.get("isAvailable") and "iOS" in x["name"]]; print(sorted(r,key=lambda x:[int(n) for n in x["version"].split(".")])[-1]["identifier"])')
    type=$(xcrun simctl list devicetypes -j | /usr/bin/python3 -c 'import json,re,sys; print([d["identifier"] for d in json.load(sys.stdin)["devicetypes"] if re.search(sys.argv[1],d["name"])][-1])' "$1")
    id=$(xcrun simctl create "np-$RANDOM" "$type" "$runtime")
  fi
  echo "$id"
}
IPHONE=$(pick '^iPhone (13|12) mini$|^iPhone 1[67]e?$'); IPAD=$(pick '^iPad (Air|Pro) 11-inch|^iPad Air')
for id in "$IPHONE" "$IPAD"; do
  xcrun simctl boot "$id" 2>/dev/null || true
done
for id in "$IPHONE" "$IPAD"; do
  xcrun simctl bootstatus "$id" -b >/dev/null
  xcrun simctl status_bar "$id" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 >/dev/null 2>&1 || true
  xcrun simctl install "$id" "$APP" || { sleep 8; xcrun simctl install "$id" "$APP"; }
done

while IFS='|' read -r name devices looks size wait args; do
  name=$(echo "$name" | xargs); [ -z "$name" ] && continue; [ "${name:0:1}" = "#" ] && continue
  for which in $(echo "$devices" | tr ',' ' '); do
    id=$([ "$which" = ipad ] && echo "$IPAD" || echo "$IPHONE")
    for look in $(echo "$looks" | tr ',' ' '); do
      xcrun simctl ui "$id" appearance "$look" || true
      xcrun simctl ui "$id" content_size "$(echo "$size" | xargs)" || true
      xcrun simctl terminate "$id" "$BUNDLE" 2>/dev/null || true
      # shellcheck disable=SC2086 — the arguments are meant to split
      eval "xcrun simctl launch $id $BUNDLE $args" >/dev/null
      sleep "$(echo "$wait" | xargs)"
      xcrun simctl io "$id" screenshot --type=png "$OUT/$which-$name-$look.png" >/dev/null 2>&1
      # Did it stay open?
      xcrun simctl spawn "$id" launchctl list 2>/dev/null | grep -q "$BUNDLE" || { echo "CLOSED BY ITSELF: $which $name $look"; touch "$OUT/failed"; }
    done
  done
done < "$HERE/shots.txt"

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
[ ! -e "$OUT/failed" ]
