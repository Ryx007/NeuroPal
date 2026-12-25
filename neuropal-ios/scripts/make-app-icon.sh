#!/bin/bash
# Draws the app icon: the mark of the web app (neuropal-platform/src/app/icon.svg)
# without its frame, as iOS wants it: one picture for any look, one for the dark
# Home Screen (no background, iOS puts its own behind it) and one in greys that
# iOS tints. Needs rsvg-convert (brew install librsvg). Xcode makes every size.
set -euo pipefail
cd "$(dirname "$0")/../NeuroPal/Assets.xcassets/AppIcon.appiconset"
draw() { # file, background, letter, dot
  rsvg-convert -w 1024 -h 1024 -o "$1" <<SVG
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
  <defs><linearGradient id="grey" x2="0" y2="1"><stop stop-color="#313131"/><stop offset="1" stop-color="#141414"/></linearGradient></defs>
  <rect width="64" height="64" fill="$2"/>
  <g transform="translate(-1.7 2)">
    <path d="M19 47V17l26 30V17" fill="none" stroke="$3" stroke-width="7" stroke-linecap="square" stroke-linejoin="miter"/>
    <circle cx="49" cy="15" r="5.5" fill="$4"/>
  </g>
</svg>
SVG
}
draw AppIcon-1024.png "#141416" "#F2F2F0" "#FF3D2E"
draw AppIcon-dark-1024.png none "#F2F2F0" "#FF3D2E"
draw AppIcon-tinted-1024.png "url(#grey)" "#F2F2F2" "#9A9A9A"
