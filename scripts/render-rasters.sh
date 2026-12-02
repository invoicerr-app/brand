#!/usr/bin/env bash
# Renders every raster in png/ and preview/ from its vector source, into the directory given as $1.
# The recipe is the one PROVENANCE.md records: librsvg at the target width, never a resample of a
# smaller bitmap; the README previews then get the dark page background baked in.
set -euo pipefail
out="${1:?usage: render-rasters.sh <output-dir>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$out/png" "$out/preview"

# target, source, width
while read -r target src width; do
  [ -z "$target" ] && continue
  rsvg-convert -w "$width" "$root/logo/$src" -o "$out/$target"
done <<'LIST'
png/lockup-1024.png lockup.svg 1024
png/lockup-512.png lockup.svg 512
png/lockup-white-1024.png lockup-white.svg 1024
png/mark-duo-256.png mark-duo.svg 256
png/mark-duo-512.png mark-duo.svg 512
png/mark-white-512.png mark-white.svg 512
png/wordmark-512.png wordmark.svg 512
png/wordmark-white-512.png wordmark-white.svg 512
LIST

# target, source, width, border in pixels
while read -r target src width border; do
  [ -z "$target" ] && continue
  rsvg-convert -w "$width" "$root/logo/$src" \
    | convert - -background '#0a1215' -alpha remove -bordercolor '#0a1215' -border "$border" "$out/$target"
done <<'LIST'
preview/lockup-white-on-dark.png lockup-white.svg 1024 40
preview/wordmark-white-on-dark.png wordmark-white.svg 1024 40
preview/mark-white-on-dark.png mark-white.svg 512 0
LIST
