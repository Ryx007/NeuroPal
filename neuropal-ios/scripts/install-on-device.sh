#!/bin/bash
# Puts NeuroPal on your own iPhone or iPad from this Mac, with a free Apple ID.
#
#   1. Xcode, with your Apple ID in it (Xcode, Settings, Accounts)
#   2. the iPhone on its cable, unlocked, Developer Mode on
#   3. scripts/install-on-device.sh
#
# It installs beside a released NeuroPal, with names of its own (io.neuropal.ios.dev).
# Nothing in this folder changes: it builds a copy in ~/Library/Caches/NeuroPal-install.
#
# More than one of something? NP_DEVICE="Ryx's iPad", NP_TEAM=ABCDE12345, and
# NP_ID_SUFFIX=.mine when the names are taken.
set -uo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$HOME/Library/Caches/NeuroPal-install"
SUFFIX="${NP_ID_SUFFIX:-.dev}"
APP_ID="io.neuropal.ios$SUFFIX"

say() { printf '%s\n' "$@"; }
stop() { printf '\n%s\n' "$1"; shift; for line in "$@"; do printf '  %s\n' "$line"; done; exit 1; }

# ---------------------------------------------------------------- What it needs

[ "$(uname)" = Darwin ] || stop "This runs on a Mac."
case "$(xcode-select -p 2>/dev/null)" in
  *.app/*) ;;
  *) stop "Xcode is missing, or this Mac uses only the command line tools." \
       "Get Xcode from the App Store and open it once, then:" \
       "sudo xcode-select -s /Applications/Xcode.app" ;;
esac
xcodebuild -version >/dev/null 2>&1 || stop "Xcode isn't ready yet. Open it once and let it finish, or run:" "sudo xcodebuild -runFirstLaunch"
command -v xcodegen >/dev/null || stop "XcodeGen is missing. It makes the Xcode project from project.yml." "brew install xcodegen" "(Homebrew itself: https://brew.sh)"

# The team of the Apple ID that is signed in to Xcode: where Xcode keeps it, else
# from the certificate it made. A paid team first.
read -r TEAM KIND <<<"$(defaults export com.apple.dt.Xcode - 2>/dev/null | python3 -c '
import plistlib, sys
try: xcode = plistlib.loads(sys.stdin.buffer.read())
except Exception: sys.exit()
teams = [t for key in ("IDEProvisioningTeamByIdentifier", "IDEProvisioningTeams") for ts in (xcode.get(key) or {}).values() for t in ts]
teams.sort(key=lambda t: bool(t.get("isFreeProvisioningTeam")))
if teams: print(teams[0].get("teamID", ""), "free" if teams[0].get("isFreeProvisioningTeam") else "paid")')"
[ -z "${NP_TEAM:-}" ] || { TEAM="$NP_TEAM"; KIND=""; }
[ -n "$TEAM" ] || TEAM="$(security find-certificate -c "Apple Development" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null |
  sed -nE 's/.*OU ?= ?([A-Z0-9]{10}).*/\1/p')"
[ -n "$TEAM" ] || stop "No Apple ID in Xcode yet." "Open Xcode, Settings, Accounts, and add yours. A free one is enough." "Then run this again."

mkdir -p "$WORK"
xcrun devicectl list devices --timeout 20 --json-output "$WORK/devices.json" >/dev/null 2>&1
FOUND="$(NP_DEVICE="${NP_DEVICE:-}" python3 - "$WORK/devices.json" <<'PY'
import json, os, sys
try: devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: devices = []
wanted, found = os.environ["NP_DEVICE"].lower(), []
for d in devices:
    hardware, properties, link = (d.get(k) or {} for k in ("hardwareProperties", "deviceProperties", "connectionProperties"))
    name = properties.get("name") or ""
    if hardware.get("deviceType") not in ("iPhone", "iPad") or wanted not in name.lower(): continue
    if link.get("tunnelState") == "unavailable" or link.get("pairingState") not in (None, "paired"): continue
    order = (link.get("transportType") != "wired", hardware["deviceType"] != "iPhone")
    found.append((order, d["identifier"], hardware.get("udid") or d["identifier"], properties.get("developerModeStatus") or "", name))
for f in sorted(found)[:1]: print("\t".join(f[1:]))
PY
)"
IFS=$'\t' read -r DEVICE UDID DEVMODE NAME <<<"$FOUND"
[ -n "${DEVICE:-}" ] || stop "No iPhone or iPad found${NP_DEVICE:+ called \"$NP_DEVICE\"}." \
  "Connect it with its cable, unlock it, and tap Trust when it asks." "Then run this again."
[ "$DEVMODE" != disabled ] || stop "Developer Mode is off on $NAME." \
  "On the device: Settings, Privacy & Security, Developer Mode. It restarts." "Then run this again."

# --------------------------------------------------------------------- Building

say "Building NeuroPal for $NAME. The first time takes some minutes."
mkdir -p "$WORK/packages/tokens"
rsync -a --delete --exclude .build --exclude build --exclude '*.xcodeproj' "$HERE/" "$WORK/neuropal-ios/" &&
  rsync -a --delete "$HERE/../packages/tokens/fonts/" "$WORK/packages/tokens/fonts/" || stop "Couldn't copy the app to $WORK."
cd "$WORK/neuropal-ios" && xcodegen generate --quiet || stop "XcodeGen couldn't make the project (see above)."

LOG="$WORK/build.log"
trouble() { # what the log says, in words
  if grep -q "maximum number of apps for free development profiles" "$LOG"; then
    stop "A free Apple ID can have three apps of its own on a device." "Delete one from $NAME, then run this again."
  elif grep -qE "maximum App ID limit|maximum number of App IDs" "$LOG"; then
    stop "A free Apple ID can make ten app names in seven days, and they are used up." "Try again in a few days."
  elif grep -qE "cannot be registered to your development team|is not available. Please enter a different string|An App ID with Identifier .* is not available" "$LOG"; then
    stop "The name $APP_ID belongs to someone else's Apple ID." "Choose another ending, for example:" "NP_ID_SUFFIX=.$(whoami | tr -cd 'a-z0-9') $0"
  elif grep -qE "No Accounts|No Account for Team|Your session has expired|Unable to log in|requires a development team" "$LOG"; then
    stop "Xcode can't sign with team $TEAM." "Open Xcode, Settings, Accounts, and sign in again." "Then run this again."
  elif grep -qE "PLA Update available|agree to the latest" "$LOG"; then
    stop "Apple has new terms to accept." "Sign in at https://developer.apple.com/account, then run this again."
  elif grep -qiE "device (is|was) locked|passcode protected|could not be unlocked" "$LOG"; then
    stop "$NAME is locked." "Unlock it, keep it unlocked, then run this again."
  elif grep -qE "Unable to find a destination|is not available for this device|DeveloperDiskImage|may need to be prepared|platform is not installed" "$LOG"; then
    stop "This Xcode can't build for the iOS on $NAME." "Update Xcode, or open Xcode, Settings, Components and get that iOS version."
  fi
  grep -E "error: " "$LOG" | sort -u | head -12
  stop "$1" "The whole log: $LOG"
}
xcodebuild -project NeuroPal.xcodeproj -scheme NeuroPal -configuration Release -destination "id=$UDID" -derivedDataPath "$WORK/build" \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$TEAM" NP_ID_SUFFIX="$SUFFIX" build >"$LOG" 2>&1 || trouble "The build failed."

# ------------------------------------------------------------------- Installing

say "Installing."
xcrun devicectl device install app --device "$DEVICE" "$WORK/build/Build/Products/Release-iphoneos/NeuroPal.app" >"$LOG" 2>&1 ||
  trouble "The app is built, but $NAME didn't take it."
say "" "NeuroPal is on $NAME."
if ! xcrun devicectl device process launch --device "$DEVICE" "$APP_ID" >"$LOG" 2>&1; then
  say "If it says \"Untrusted Developer\" when you open it: Settings, General," "VPN & Device Management, tap your Apple ID, Trust."
fi
[ "${KIND:-}" = paid ] ||
  say "" "With a free Apple ID it opens for 7 days, the calming steps too. Run this again" "before then: what you have in the app stays."
