#!/usr/bin/env bash
# Builds Encore.app from source.
#   ./build.sh              build into ./build/Encore.app
#   ./build.sh --install    build, copy to /Applications and open it
#   ./build.sh --universal  build for Apple silicon and Intel together
#   ./build.sh --dmg        also make ./build/Encore.dmg
set -euo pipefail

APP_NAME="Encore"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL=0
UNIVERSAL=0
DMG=0

for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --universal) UNIVERSAL=1 ;;
    --dmg) DMG=1 ;;
    -h|--help)
      sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "Unknown option: $arg (try --help)" >&2
      exit 1
      ;;
  esac
done

if [[ "$(uname)" != "Darwin" ]]; then
  echo "Encore builds on a Mac." >&2
  exit 1
fi
if ! xcrun --find swift >/dev/null 2>&1; then
  echo "Swift isn't installed. Install the Xcode Command Line Tools first:" >&2
  echo "  xcode-select --install" >&2
  exit 1
fi

echo "==> Building $APP_NAME"
PROGRAMS=()
build_for() {
  swift build --package-path "$ROOT" -c release "$@"
  PROGRAMS+=("$(swift build --package-path "$ROOT" -c release "$@" --show-bin-path)/$APP_NAME")
}
if [[ "$UNIVERSAL" -eq 1 ]]; then
  # One processor type at a time. Asking for both at once only works with the full Xcode app.
  build_for --arch arm64
  build_for --arch x86_64
else
  build_for
fi

APP="$ROOT/build/$APP_NAME.app"
echo "==> Putting $APP_NAME.app together"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [[ "${#PROGRAMS[@]}" -gt 1 ]]; then
  lipo -create "${PROGRAMS[@]}" -output "$APP/Contents/MacOS/$APP_NAME"
else
  cp "${PROGRAMS[0]}" "$APP/Contents/MacOS/$APP_NAME"
fi
strip -x "$APP/Contents/MacOS/$APP_NAME" 2>/dev/null || true
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp -R "$ROOT/Resources/Fonts" "$ROOT/Resources/Scene" "$ROOT/Resources/Browser" "$APP/Contents/Resources/"
cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE.txt"

echo "==> Signing it for this Mac"
codesign --force --sign - --identifier io.github.bl4ck0uc4st.Encore "$APP" >/dev/null
codesign --verify --strict "$APP"

if [[ "$DMG" -eq 1 ]]; then "$ROOT/scripts/make_dmg.sh" "$APP" "$ROOT/build/$APP_NAME.dmg"; fi

if [[ "$INSTALL" -eq 1 ]]; then
  if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
    echo "==> Quitting the running $APP_NAME"
    osascript -e "tell application id \"io.github.bl4ck0uc4st.Encore\" to quit" >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do pgrep -x "$APP_NAME" >/dev/null 2>&1 || break; sleep 0.5; done
    pkill -x "$APP_NAME" 2>/dev/null || true
  fi
  DEST="/Applications/$APP_NAME.app"
  echo "==> Installing to $DEST"
  if ! { rm -rf "$DEST" && ditto "$APP" "$DEST"; } 2>/dev/null; then
    DEST="$HOME/Applications/$APP_NAME.app"
    echo "    /Applications isn't writable, using $DEST"
    mkdir -p "$HOME/Applications"
    rm -rf "$DEST"
    ditto "$APP" "$DEST"
  fi
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" >/dev/null 2>&1 || true
  open "$DEST"
  echo "==> Done. $APP_NAME is open."
else
  echo "==> Built $APP"
  echo "    Open it with:  open \"$APP\""
  echo "    Or install it: ./build.sh --install"
fi
