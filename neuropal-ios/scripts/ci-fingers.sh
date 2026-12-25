#!/bin/bash
# The app under real fingers in the simulator, on GitHub's Mac machines (or any Mac):
# everything in NeuroPalUITests but the accessibility audits (they are for a person to read).
#   scripts/ci-fingers.sh <output folder> <iphone|ipad>
# For a test that fails, the folder has the log, the film and the screen at that moment.
# Every film is looked through for white flashes (the tests run in the dark look).
set -uo pipefail
mkdir -p "$1"; OUT="$(cd "$1" && pwd)"; WHICH="$2"; HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/ci-sim.sh"
say "starting $WHICH $ID"
LIMIT=900 sim bootstatus "$ID" -b >/dev/null || exit 1
sim ui "$ID" appearance dark; sim ui "$ID" content_size large
say "started"

export NP_DERIVED="$PWD/dd-fingers"
NP_SKIP_TESTING=NeuroPalUITests/AccessibilityAuditTests NP_IPHONE_ID="$ID" NP_IPAD_ID="$ID" \
  NP_UITEST_TIMEOUT=1500 zsh "$HERE/mac-build.sh" ui-test "$WHICH"
RC=$?
result=$(ls -td "$NP_DERIVED"/Logs/Test/*.xcresult 2>/dev/null | head -1)
if [ $RC -ne 0 ]; then
  cp "$NP_DERIVED.uitest.log" "$OUT/" 2>/dev/null
  grep -E "error: " "$NP_DERIVED.uitest.log" | sed "s|$PWD/||g" | sort -u | head -30
  [ -z "$result" ] || xcrun xcresulttool export attachments --only-failures --path "$result" --output-path "$OUT/attachments" >/dev/null 2>&1 ||
    xcrun xcresulttool export attachments --path "$result" --output-path "$OUT/attachments" >/dev/null 2>&1
fi
if [ -n "$result" ]; then
  say "looking through the films"
  FILMS="$(mktemp -d)"
  xcrun xcresulttool export attachments --path "$result" --output-path "$FILMS" >/dev/null 2>&1
  swift "$HERE/film-check.swift" "$FILMS" || {
    # (told, not failed: the machines draw one frame a second at times)
    mkdir -p "$OUT/films" && cp "$FILMS"/*.mp4 "$FILMS/manifest.json" "$OUT/films/" 2>/dev/null
  }
fi
exit $RC
