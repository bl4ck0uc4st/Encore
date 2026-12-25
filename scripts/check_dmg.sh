#!/usr/bin/env bash
# Opens a disk image quietly, checks what's inside, and closes it again.
#   scripts/check_dmg.sh <Encore.dmg> [--universal] [--designed]
#   --designed   it has to have the drawn window, not the plain one
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DMG="${1:?usage: scripts/check_dmg.sh <Encore.dmg> [--universal] [--designed]}"
shift
DESIGNED=0
APP_OPTIONS=()
for arg in "$@"; do
  case "$arg" in
    --designed) DESIGNED=1 ;;
    --universal) APP_OPTIONS+=(--universal) ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done
fail() { echo "FAILED: $*" >&2; exit 1; }

hdiutil verify -quiet "$DMG" || fail "the disk image is damaged"
FORMAT="$(hdiutil imageinfo -format "$DMG" 2>/dev/null)"
case "$FORMAT" in
  UDZO|ULFO|ULMO|UDBZ) echo "Compressed and read-only ($FORMAT), $(stat -f %z "$DMG") bytes" ;;
  *) fail "it isn't compressed and read-only ($FORMAT)" ;;
esac

VOLUME="$(mktemp -d "${TMPDIR:-/tmp}/encore-check.XXXXXX")"
hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$VOLUME" "$DMG"
trap 'hdiutil detach -quiet "$VOLUME" || hdiutil detach -quiet -force "$VOLUME"; rmdir "$VOLUME" 2>/dev/null || true' EXIT

ls -lA "$VOLUME" | tail -n +2 | sed 's/^/  /'
[[ "$(readlink "$VOLUME/Applications")" == "/Applications" ]] || fail "there's no link to Applications"
if [[ "$DESIGNED" -eq 1 ]]; then
  for item in .DS_Store .background.tiff .VolumeIcon.icns; do [[ -s "$VOLUME/$item" ]] || fail "$item is missing, so the window is plain"; done
  [[ "$(xattr -px com.apple.FinderInfo "$VOLUME" | tr -d ' \n' | cut -c 17-20)" == "0400" ]] || fail "the volume icon isn't switched on"
  # Two pictures in one file: one for ordinary displays and one for Retina.
  [[ "$(tiffutil -info "$VOLUME/.background.tiff" 2>/dev/null | grep -c 'Image Width')" -eq 2 ]] || fail "the background isn't in two sizes"
elif [[ ! -f "$VOLUME/.background.tiff" ]]; then
  cmp -s "$ROOT/scripts/Install Encore.txt" "$VOLUME/Install Encore.txt" || fail "the plain disk image is missing its installation guide"
fi
"$ROOT/scripts/check_app.sh" "$VOLUME/Encore.app" ${APP_OPTIONS[@]+"${APP_OPTIONS[@]}"}
echo "The disk image is fine."
