# Shared by ci-shots.sh and ci-fingers.sh, which set WHICH to iphone or ipad:
# commands with a time limit, and ID, the simulator to use.
say() { echo "$(date +%H:%M:%S) $*"; }

# `limit 60 command …`: macOS has no `timeout`.
limit() {
  perl -e 'my $s = shift; my $p = fork; if (!$p) { exec @ARGV or exit 127 }
    $SIG{ALRM} = sub { kill 9, $p; exit 124 }; alarm $s; waitpid $p, 0; exit($? >> 8)' "$@" </dev/null
}
sim() {
  local rc=0; limit "${LIMIT:-60}" xcrun simctl "$@" || rc=$?
  [ $rc -eq 0 ] || say "simctl $1: $([ $rc -eq 124 ] && echo "no answer after ${LIMIT:-60} s" || echo "exit $rc")" >&2
  return $rc
}

# The newest runtime there is, on a small phone (like the owner's 12 mini) or an iPad.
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
case "$WHICH" in
  iphone) ID=$(pick '^iPhone (13|12) mini$|^iPhone 1[67]e?$') ;;
  ipad) ID=$(pick '^iPad (Air|Pro) 11-inch|^iPad Air') ;;
  *) echo "iphone or ipad?"; exit 2 ;;
esac
