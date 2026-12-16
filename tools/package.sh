#!/usr/bin/env bash
# Build build/Farmhand-<version>.zip with the Farmhand folder at the zip root (what WowUp expects).
# Only the .toc and the files it lists are packaged.
set -euo pipefail
VERSION="${1:?usage: tools/package.sh v0.1.0}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
SRC="$ROOT/Farmhand"
rm -rf "$BUILD"
mkdir -p "$BUILD/Farmhand"
cp "$SRC/Farmhand.toc" "$BUILD/Farmhand/"
grep -E '^[^#].*\.(lua|xml)\s*$' "$SRC/Farmhand.toc" | tr -d '\r' | sed 's#\\#/#g' | while read -r f; do
  f="$(echo "$f" | xargs)"
  [ -f "$SRC/$f" ] || { echo "missing file listed in TOC: $f" >&2; exit 1; }
  mkdir -p "$BUILD/Farmhand/$(dirname "$f")"
  cp "$SRC/$f" "$BUILD/Farmhand/$f"
done
sed -i "s/@project-version@/${VERSION#v}/" "$BUILD/Farmhand/Farmhand.toc"
(cd "$BUILD" && zip -qr "Farmhand-$VERSION.zip" Farmhand)
echo "$BUILD/Farmhand-$VERSION.zip"
