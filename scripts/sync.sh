#!/usr/bin/env bash
# Brings this repository back in line with the product repositories, the way PROVENANCE.md says it
# is built: copy each source byte for byte, re-derive the recoloured SVGs, and regenerate from the
# vector every raster whose SVG moved. Never resamples a bitmap, never touches a file whose source
# did not change.
#
#   scripts/sync.sh <invoicerr checkout (dev)> <landing checkout (main)> <report file>
#
# Writes a Markdown report of what moved, and appends a dated entry to PROVENANCE.md when something
# did. Exits non-zero if the derivation recipe no longer reproduces the committed derived files, which
# would mean the recipe below is out of date and a person has to look.
set -euo pipefail
inv="$(cd "${1:?invoicerr checkout}" && pwd)"
lan="$(cd "${2:?landing checkout}" && pwd)"
report="${3:?report file}"
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
: > "$report"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# This repository <TAB> source. The favicon list is every file already in favicon/.
sources() {
  printf '%s\t%s\n' \
    logo/mark.svg "$inv/frontend/public/brand/logo-mark.svg" \
    logo/lockup.svg "$inv/frontend/public/brand/logo-full.svg" \
    logo/lockup-ink.svg "$inv/frontend/public/brand/logo-black.svg" \
    logo/lockup-white.svg "$inv/frontend/public/brand/logo-white.svg" \
    logo/wordmark.svg "$inv/frontend/public/brand/logo-wordmark.svg" \
    logo/app-icon.svg "$inv/frontend/public/brand/logo-icon.svg" \
    social/og.jpg "$lan/public/og.jpg"
  for f in favicon/*; do printf '%s\t%s\n' "$f" "$inv/frontend/public/$(basename "$f")"; done
}

# The three recoloured SVGs, exactly as PROVENANCE.md "Derived" describes them.
derive_mark_duo() {   # second fill to azure, clip-path ids renamed
  sed 's/fa-\([ab]\)-m1/fa-\1-duo/g' "$1" | perl -0pe 's/(.*)fill="#0f1f2a"/$1fill="#0099cb"/s'
}
derive_mark_white() { # both fills to white, clip-path ids renamed
  sed -e 's/fa-\([ab]\)-m1/fa-\1-wm/g' -e 's/#0f1f2a/#ffffff/g' "$1"
}
derive_wordmark_white() {
  sed 's/#0f1f2a/#ffffff/g' "$1"
}
derive_all() { # $1 = directory holding logo/, writes the derived files next to it
  derive_mark_duo "$1/logo/mark.svg" > "$1/logo/mark-duo.svg"
  derive_mark_white "$1/logo/mark.svg" > "$1/logo/mark-white.svg"
  derive_wordmark_white "$1/logo/wordmark.svg" > "$1/logo/wordmark-white.svg"
  for f in mark-duo mark-white wordmark-white; do
    [ "$f" = mark-duo ] && continue
    if grep -q -- '-m1\|#0f1f2a' "$1/logo/$f.svg"; then
      echo "::error::derivation of logo/$f.svg left source ids or ink behind"; return 1
    fi
  done
  if grep -q -- '-m1' "$1/logo/mark-duo.svg" || ! grep -q 'fill="#0099cb"' "$1/logo/mark-duo.svg"; then
    echo "::error::derivation of logo/mark-duo.svg left source ids behind or has no azure half"; return 1
  fi
}

# 1. Self-check: the recipe must still turn the committed sources into the committed derived files.
mkdir -p "$work/check/logo"
cp logo/mark.svg logo/wordmark.svg "$work/check/logo/"
derive_all "$work/check"
for f in mark-duo mark-white wordmark-white; do
  if ! cmp -s "$work/check/logo/$f.svg" "logo/$f.svg"; then
    echo "::error file=logo/$f.svg::the derivation recipe in scripts/sync.sh no longer reproduces this file"
    exit 1
  fi
done

# 2. Copy every source that differs.
copied=()
missing=()
while IFS=$'\t' read -r dest src; do
  if [ ! -f "$src" ]; then missing+=("$dest (${src#"$inv/"})"); continue; fi
  if ! cmp -s "$src" "$dest"; then cp "$src" "$dest"; copied+=("$dest"); fi
done < <(sources)

# 3. Re-derive, and find every SVG that moved (copied or derived).
derive_all "$root"
moved_svgs=$(git status --porcelain -- logo | awk '{print $2}' | sed 's#^logo/##' | sort -u)

# 4. Regenerate only the rasters whose SVG moved.
regenerated=()
if [ -n "$moved_svgs" ]; then
  scripts/render-rasters.sh "$work/rendered"
  for target in png/*.png preview/*.png; do
    src=$(grep -o "^$target [^ ]*" scripts/render-rasters.sh | awk '{print $2}')
    if [ -n "$src" ] && grep -qx "$src" <<<"$moved_svgs"; then
      cp "$work/rendered/$target" "$target"; regenerated+=("$target")
    fi
  done
fi

# 5. DESIGN.md is transcribed by hand; flag it when index.css moved since the last transcription.
css_md5=$(md5sum < "$inv/frontend/src/index.css" | cut -c1-32)
css_moved=0
if [ "$css_md5" != "$(cat .sync/index.css.md5)" ]; then css_moved=1; echo "$css_md5" > .sync/index.css.md5; fi

inv_sha=$(git -C "$inv" rev-parse --short=8 HEAD)
lan_sha=$(git -C "$lan" rev-parse --short=7 HEAD)
{
  echo "Compared with \`invoicerr\` \`dev\` at \`$inv_sha\` and \`landing\` \`main\` at \`$lan_sha\`."
  echo
  if [ ${#copied[@]} -gt 0 ]; then echo "Copied again:"; printf -- '- `%s`\n' "${copied[@]}"; echo; fi
  if [ -n "$moved_svgs" ]; then echo "SVGs that moved (copied or re-derived):"; printf -- '- `logo/%s`\n' $moved_svgs; echo; fi
  if [ ${#regenerated[@]} -gt 0 ]; then echo "Regenerated from the vector with \`scripts/render-rasters.sh\`:"; printf -- '- `%s`\n' "${regenerated[@]}"; echo; fi
  if [ ${#missing[@]} -gt 0 ]; then echo "Source no longer found (copy kept, a person should decide):"; printf -- '- `%s`\n' "${missing[@]}"; echo; fi
  if [ "$css_moved" = 1 ]; then
    echo "\`frontend/src/index.css\` changed since \`DESIGN.md\` was last transcribed (md5 now \`$css_md5\`)."
    echo "\`DESIGN.md\` is written by hand and is **not** updated by this pull request: re-transcribe it before merging."
    echo
  fi
} > "$report"

if [ ${#copied[@]} -eq 0 ] && [ ${#missing[@]} -eq 0 ] && [ "$css_moved" = 0 ] && [ -z "$moved_svgs" ]; then
  echo "In sync." >> "$report"
  exit 0
fi

# 6. Record the re-sync in PROVENANCE.md, which ends with the "Re-syncs" section.
{
  echo
  echo "### $(date -u +%Y-%m-%d) - automatic re-sync"
  echo
  echo "Opened by the \`Sync\` workflow (\`.github/workflows/sync.yml\`)."
  sed 's/^# //' "$report"
} >> PROVENANCE.md
