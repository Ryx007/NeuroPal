#!/usr/bin/env bash
# Builds the web app from this checkout and starts serving it.
#
#   ./update-web.sh                 build, switch, restart `web`
#   ./update-web.sh --files-only    build and switch only (bootstrap.sh starts it)
#   ./update-web.sh --back          return to the version before
#
# The build runs in a throw-away container that may use 900 MB and is the
# first thing the kernel stops when memory runs out: this server is shared.
# Each version gets a folder of its own; `current` points at the one being
# served, so a build that fails never replaces a working one.
set -euo pipefail
cd "$(dirname "$0")"
REPO="$(cd ../.. && pwd)"
WEB="$PWD/web"
API="${NP_API_URL:-https://api.ryx007.work}"
# The container reads these as an ordinary user (bootstrap.sh runs with 077).
umask 022
mkdir -p "$WEB/versions"
chmod 755 "$WEB" "$WEB/versions"

serve() { ln -sfn "versions/$1" "$WEB/current.new" && mv -Tf "$WEB/current.new" "$WEB/current"; }
restart() { docker compose up -d web && docker compose restart web; }
now() { [ -L "$WEB/current" ] && basename "$(readlink "$WEB/current")" || true; }

if [ "${1:-}" = "--back" ]; then
    before="$(cat "$WEB/previous" 2>/dev/null || true)"
    [ -n "$before" ] && [ -d "$WEB/versions/$before" ] || { echo "update-web: there is no version to go back to" >&2; exit 1; }
    now > "$WEB/previous.new"; serve "$before"; mv "$WEB/previous.new" "$WEB/previous"
    restart; echo "web: back to $before"; exit 0
fi

# The version is the content of the app's folder (and of the server address
# built into it): the same content is never built twice.
NEW="$( { git -C "$REPO" rev-parse HEAD:neuropal-platform; echo "$API"; } | sha256sum | cut -c1-12)"
OLD="$(now)"
if [ -d "$WEB/versions/$NEW" ]; then
    echo "web: $NEW is already built"
else
    free="$(awk '/^MemAvailable:/ {print int($2/1024)}' /proc/meminfo)"
    if [ "$free" -lt "${NP_WEB_BUILD_FREE:-1100}" ]; then
        echo "update-web: only $free MB of memory are free, and building needs 1100. Nothing was changed; try again later." >&2
        exit 1
    fi
    echo "web: building $NEW (about two minutes)"
    part="$WEB/versions/.$NEW.part"
    [ ! -e "$part" ] || find "$part" -delete
    mkdir -p "$part"
    git -C "$REPO" archive HEAD:neuropal-platform | docker run --rm -i --name neuropal-web-build \
        --memory 900m --memory-swap 900m --cpus 1.5 --pids-limit 400 --oom-score-adj 1000 \
        --dns 1.1.1.1 --dns 9.9.9.9 \
        -e NEXT_PUBLIC_API_BASE_URL="$API" -e NEXT_TELEMETRY_DISABLED=1 -e NODE_OPTIONS=--max-old-space-size=512 \
        -v "$part:/out" node:22-bookworm-slim sh -euc '
            mkdir /app && cd /app && tar -x
            npm ci --no-audit --no-fund --loglevel=error
            npm run build > /tmp/build.log 2>&1 || { tail -40 /tmp/build.log; exit 1; }
            cp -R out /out/site
            cp scripts/serve.mjs scripts/csp.mjs /out/
            chmod -R a+rX /out' ||
        { echo "update-web: the build failed, nothing was changed" >&2; find "$part" -delete; exit 1; }
    [ -f "$part/serve.mjs" ] && [ -f "$part/site/app/index.html" ] || { echo "update-web: the build is incomplete, nothing was changed" >&2; find "$part" -delete; exit 1; }
    mv "$part" "$WEB/versions/$NEW"
fi
if [ "$NEW" != "$OLD" ]; then
    serve "$NEW"
    [ -z "$OLD" ] || echo "$OLD" > "$WEB/previous"
    # keep this one and the one before
    for d in "$WEB"/versions/*/; do
        v="$(basename "$d")"
        [ "$v" = "$NEW" ] || [ "$v" = "$OLD" ] || find "$d" -delete
    done
    echo "web: now serving $NEW"
fi
[ "${1:-}" = "--files-only" ] || restart
