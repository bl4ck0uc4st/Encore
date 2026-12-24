#!/usr/bin/env bash
# Checks a finished Encore.app before anyone uses it.
#   scripts/check_app.sh <Encore.app> [--universal] [--launch]
#   --universal   it has to run on Apple silicon and Intel
#   --launch      open it, make sure it keeps running, and quit it again
set -euo pipefail

APP="${1:?usage: scripts/check_app.sh <Encore.app> [--universal] [--launch]}"
shift
UNIVERSAL=0
LAUNCH=0
for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=1 ;;
    --launch) LAUNCH=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

PLIST="$APP/Contents/Info.plist"
PROGRAM="$APP/Contents/MacOS/Encore"
fail() { echo "FAILED: $*" >&2; exit 1; }
value() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST"; }

[[ -x "$PROGRAM" ]] || fail "there's no program inside"
plutil -lint "$PLIST" >/dev/null || fail "Info.plist is broken"
[[ "$(value CFBundleIdentifier)" == "io.github.bl4ck0uc4st.Encore" ]] || fail "the bundle identifier is wrong"
[[ -s "$APP/Contents/Resources/AppIcon.icns" ]] || fail "the icon is missing"
[[ -s "$APP/Contents/Resources/LICENSE.txt" ]] || fail "the licence is missing"
for file in Fonts/DMSans-Regular.ttf Fonts/DMSans-Medium.ttf Fonts/DMSans-SemiBold.ttf Fonts/DMSans-Bold.ttf Fonts/OFL.txt Scene/day.jpg Scene/night.jpg Scene/meadow.png Browser/buttons.html; do
  [[ -s "$APP/Contents/Resources/$file" ]] || fail "$file is missing"
done
echo "Encore $(value CFBundleShortVersionString), build $(value CFBundleVersion)"

codesign --verify --deep --strict --verbose=2 "$APP" 2>&1 | sed 's/^/  /'
[[ "${PIPESTATUS[0]}" -eq 0 ]] || fail "the signature doesn't fit"

ARCHS="$(lipo -archs "$PROGRAM")"
echo "  processors: $ARCHS"
if [[ "$UNIVERSAL" -eq 1 ]]; then
  for arch in arm64 x86_64; do [[ " $ARCHS " == *" $arch "* ]] || fail "it has no $arch part"; done
fi

for arch in $ARCHS; do
  oldest="$(xcrun vtool -arch "$arch" -show-build "$PROGRAM" | awk '$1 == "minos" { print $2 }')"
  [[ "$oldest" == "$(value LSMinimumSystemVersion)" ]] || fail "the $arch part needs macOS $oldest"
  # Anything outside these two folders exists only on the Mac that built it.
  strays="$(otool -arch "$arch" -L "$PROGRAM" | tail -n +2 | awk '{ print $1 }' | grep -v -E '^(/usr/lib/|/System/Library/)' || true)"
  [[ -z "$strays" ]] || fail "the $arch part needs files other Macs don't have: $strays"
done
echo "  runs on macOS $(value LSMinimumSystemVersion) and later, needs only what macOS has"

if [[ "$LAUNCH" -eq 1 ]]; then
  open -n "$APP"
  sleep 6
  pid="$(pgrep -nx Encore)" || fail "it doesn't stay open"
  sleep 4
  kill -0 "$pid" 2>/dev/null || fail "it closed by itself"
  echo "  starts and keeps running"
  osascript -e 'tell application id "io.github.bl4ck0uc4st.Encore" to quit' >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6; do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
  kill "$pid" 2>/dev/null || true
fi
echo "The app is fine."
