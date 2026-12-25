#!/usr/bin/env bash
# Packs Encore.app into a disk image whose window shows where to drag it.
#   scripts/make_dmg.sh <Encore.app> <output.dmg>
#
# The window is laid out by the Python package dmgbuild, which works without controlling Finder.
# It's fetched once into build/dmg-tools. If that isn't possible, for example offline, you get a
# plain disk image with the app and a link to Applications.
#   ENCORE_PLAIN_DMG=1   always make the plain one
#   ENCORE_PYTHON=path   use this Python instead of the Mac's own
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:?usage: scripts/make_dmg.sh <Encore.app> <output.dmg>}"
DMG="${2:?usage: scripts/make_dmg.sh <Encore.app> <output.dmg>}"
VOLUME="Encore"
TOOLS="$ROOT/build/dmg-tools"
NEEDS="$ROOT/scripts/dmg-requirements.txt"

if [[ ! -d "$APP" ]]; then
  echo "There's no app at $APP. Run ./build.sh first." >&2
  exit 1
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/encore-dmg.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

find_python() {
  local candidate
  for candidate in ${ENCORE_PYTHON:+"$ENCORE_PYTHON"} /usr/bin/python3 python3; do
    if "$candidate" -c 'import sys, venv, ensurepip; sys.exit(sys.version_info < (3, 9))' >/dev/null 2>&1; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

# Installs dmgbuild unless this exact set is already there. Versions and checksums are fixed.
prepare_tools() {
  local python stamp
  python="$(find_python)" || return 1
  stamp="$("$python" -V 2>&1) $(shasum -a 256 "$NEEDS" | cut -d ' ' -f 1)"
  if [[ "$(cat "$TOOLS/ready" 2>/dev/null)" == "$stamp" ]]; then return 0; fi
  rm -rf "$TOOLS"
  mkdir -p "$(dirname "$TOOLS")"
  "$python" -m venv "$TOOLS" || return 1
  "$TOOLS/bin/python" -m pip install --quiet --disable-pip-version-check --retries 2 --timeout 20 \
    --no-deps --only-binary :all: --require-hashes -r "$NEEDS" || return 1
  echo "$stamp" > "$TOOLS/ready"
}

designed() {
  prepare_tools > "$WORK/tools.log" 2>&1 || return 1
  "$TOOLS/bin/python" -I "$ROOT/scripts/dmg_layout.py" "$APP" "$WORK/$VOLUME.dmg" \
    "$ROOT/Design/disk-image.png" "$ROOT/Resources/AppIcon.icns" "$VOLUME" > "$WORK/layout.log" 2>&1
}

plain() {
  rm -rf "$WORK/files" "$WORK/$VOLUME.dmg"
  mkdir -p "$WORK/files"
  ditto "$APP" "$WORK/files/$VOLUME.app"
  ln -s /Applications "$WORK/files/Applications"
  # Plain Finder windows lack the instructions in the illustrated background.
  cp "$ROOT/scripts/Install Encore.txt" "$WORK/files/"
  hdiutil create -quiet -volname "$VOLUME" -srcfolder "$WORK/files" -fs HFS+ -format ULFO "$WORK/$VOLUME.dmg"
}

echo "==> Making the disk image"
if [[ -n "${ENCORE_PLAIN_DMG:-}" ]]; then
  plain
elif ! designed; then
  echo "    The designed window needs the Python package dmgbuild, which didn't work here:"
  cat "$WORK"/*.log 2>/dev/null | tail -n 4 | sed 's/^/      /'
  echo "    Making a plain disk image instead. It installs Encore just the same."
  plain
fi

mkdir -p "$(dirname "$DMG")"
rm -f "$DMG"
mv "$WORK/$VOLUME.dmg" "$DMG"
echo "==> Built $DMG ($(du -h "$DMG" | cut -f 1 | tr -d ' '))"
