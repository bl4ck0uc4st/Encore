#!/usr/bin/env bash
# Builds Encore.app from source.
#   ./build.sh              build into ./build/Encore.app
#   ./build.sh --install    build, copy to /Applications and open it
#   ./build.sh --universal  build for Apple silicon and Intel together
#   ./build.sh --dmg        also make ./build/Encore.dmg
#   ./build.sh --notarize   sign with Developer ID and submit the DMG to Apple
#   ./build.sh --temporary  discard Swift build files after packaging
set -euo pipefail

APP_NAME="Encore"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL=0
UNIVERSAL=0
DMG=0
NOTARIZE=0
TEMPORARY=0

for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --universal) UNIVERSAL=1 ;;
    --dmg) DMG=1 ;;
    --notarize) NOTARIZE=1; DMG=1 ;;
    --temporary) TEMPORARY=1 ;;
    -h|--help)
      sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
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

if [[ "$NOTARIZE" -eq 1 ]]; then
  if [[ "${ENCORE_SIGNING_IDENTITY:-}" != "Developer ID Application: "* || -z "${ENCORE_NOTARY_PROFILE:-}" ]]; then
    echo "Set ENCORE_SIGNING_IDENTITY to a Developer ID Application identity and ENCORE_NOTARY_PROFILE to a notarytool keychain profile." >&2
    exit 1
  fi
  if ! security find-identity -v -p codesigning | grep -F "\"$ENCORE_SIGNING_IDENTITY\"" >/dev/null; then
    echo "The requested Developer ID Application identity is unavailable in the keychain." >&2
    exit 1
  fi
  xcrun --find notarytool >/dev/null
  xcrun --find stapler >/dev/null
fi

echo "==> Building $APP_NAME"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/encore-binaries.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
PROGRAMS=()
build_for() {
  local product copy
  if [[ "$TEMPORARY" -eq 1 ]]; then set -- --scratch-path "$STAGE/swift" "$@"; fi
  swift build --package-path "$ROOT" -c release "$@"
  # Swift Build can use the same output path for both architectures.
  product="$(swift build --package-path "$ROOT" -c release "$@" --show-bin-path)/$APP_NAME"
  copy="$STAGE/$APP_NAME-${#PROGRAMS[@]}"
  cp "$product" "$copy"
  PROGRAMS+=("$copy")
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

if [[ "$NOTARIZE" -eq 1 ]]; then
  echo "==> Signing with Developer ID"
  codesign --force --sign "$ENCORE_SIGNING_IDENTITY" --options runtime --timestamp \
    --entitlements "$ROOT/Resources/Encore.entitlements" "$APP"
else
  echo "==> Signing it for this Mac"
  codesign --force --sign - --identifier io.github.bl4ck0uc4st.Encore "$APP" >/dev/null
fi
codesign --verify --strict "$APP"
if [[ "$TEMPORARY" -eq 1 ]]; then "$ROOT/scripts/check_app.sh" "$APP"; fi

IMAGE="$ROOT/build/$APP_NAME.dmg"
if [[ "$DMG" -eq 1 ]]; then "$ROOT/scripts/make_dmg.sh" "$APP" "$IMAGE"; fi
if [[ "$NOTARIZE" -eq 1 ]]; then
  echo "==> Signing the disk image and submitting it to Apple"
  codesign --force --sign "$ENCORE_SIGNING_IDENTITY" --timestamp --identifier io.github.bl4ck0uc4st.Encore.dmg "$IMAGE"
  codesign --verify --strict "$IMAGE"
  result="$ROOT/build/notarization.plist"
  xcrun notarytool submit "$IMAGE" --keychain-profile "$ENCORE_NOTARY_PROFILE" --wait --output-format plist > "$result"
  if [[ "$(/usr/libexec/PlistBuddy -c 'Print :status' "$result")" != "Accepted" ]]; then
    echo "Apple did not accept the submission. See $result for its ID." >&2
    exit 1
  fi
  xcrun stapler staple "$IMAGE"
  xcrun stapler validate "$IMAGE"
  spctl --assess --type open --context context:primary-signature --verbose "$IMAGE"
fi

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
elif [[ "$TEMPORARY" -eq 0 ]]; then
  echo "==> Built $APP"
  echo "    Open it with:  open \"$APP\""
  echo "    Or install it: ./build.sh --install"
fi
