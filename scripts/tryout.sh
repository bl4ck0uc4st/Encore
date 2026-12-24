#!/usr/bin/env bash
# Tries Encore for real: an update, quitting, a link from an iPhone, the player and the uninstaller.
#   scripts/tryout.sh <folder for pictures>
# It replaces the Encore in Applications and removes it in the end, with its tools and settings. That's why
# it only runs on build machines.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?usage: scripts/tryout.sh <folder for pictures>}"
if [[ "${CI:-}" != true ]]; then
  echo "This removes Encore from this Mac, with its settings, so it only runs on build machines." >&2
  exit 1
fi
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"

ID=io.github.bl4ck0uc4st.Encore
APP=/Applications/Encore.app
ICON="$HOME/Desktop/Encore"
SUPPORT="$HOME/Library/Application Support/Encore"
FILM=https://media.w3.org/2010/05/sintel/trailer.mp4
OTHER_FILM=https://download.blender.org/durian/trailer/sintel_trailer-480p.mp4
WORK="$(mktemp -d)"
RESULT=0

say() { echo "TRY $*"; }
check() { # what should be true, then a command that tells
  if "${@:2}"; then say "ok     $1"; else say "WRONG  $1"; RESULT=1; fi
}
process() { pgrep -nx Encore || true; }
is_gone() { [[ -z "$(process)" ]]; }
version() { /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist"; }
photograph() { screencapture -x "$OUT/$1.png" "$OUT/$1-second.png" 2>/dev/null || true; }
within() { # seconds, then a command that has to come true
  for _ in $(seq 1 $(($1 * 4))); do if "${@:2}"; then return 0; fi; sleep 0.25; done
  return 1
}
make() { # folder, version
  local app="$1/Encore.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$PROGRAM" "$app/Contents/MacOS/Encore"
  cp "$ROOT/Resources/Info.plist" "$app/Contents/"
  cp -R "$ROOT/Resources/AppIcon.icns" "$ROOT/Resources/Fonts" "$ROOT/Resources/Scene" "$ROOT/Resources/Browser" "$app/Contents/Resources/"
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $2" "$app/Contents/Info.plist"
  codesign --force --sign - --identifier "$ID" "$app" 2>/dev/null
}

sw_vers -productVersion; csrutil status
swift build --package-path "$ROOT"
PROGRAM="$(swift build --package-path "$ROOT" --show-bin-path)/Encore"

make "$WORK/old" 1.0.9
make "$WORK/new" 99.0
rm -rf "$APP" "$SUPPORT" "$ICON"
ditto "$WORK/old/Encore.app" "$APP"

# An icon on the Desktop. Started from here, Encore may use the Desktop without anyone being asked.
ENCORE_TEST_ICON=1 "$APP/Contents/MacOS/Encore" > /dev/null 2>&1 &
check "there's an icon on the Desktop" within 15 test -f "$ICON"
sleep 2; photograph icon
pkill -x Encore || true; within 10 is_gone || true

# An update, from a folder that stands in for GitHub.
mkdir "$WORK/github"
ENCORE_PLAIN_DMG=1 "$ROOT/scripts/make_dmg.sh" "$WORK/new/Encore.app" "$WORK/github/Encore.dmg"
(cd "$WORK/github" && shasum -a 256 Encore.dmg > Encore.dmg.sha256)
echo '{"tag_name": "v99.0", "body": "- **It works.** Really", "assets": []}' > "$WORK/github/release.json"
open -n --env ENCORE_TEST_RELEASE="$WORK/github" --env ENCORE_TEST_INSTALL=1 "$APP"
within 10 pgrep -nx Encore > /dev/null || true; BEFORE="$(process)"
sleep 3; photograph update
is_updated() { [[ "$(version 2>/dev/null)" == 99.0 ]]; }
is_reopened() { local now; now="$(process)"; [[ -n "$now" && "$now" != "$BEFORE" ]]; }
check "the new version is in place" within 60 is_updated
check "Encore opened again as the new version" within 60 is_reopened
check "its signature is intact" codesign --verify --strict "$APP"
sleep 3; photograph updated; pkill -x Encore || true; within 10 is_gone || true
open "$ICON"
check "the icon opens the new version" within 15 pgrep -f "^$APP/Contents/MacOS/Encore"
pkill -x Encore || true; within 10 is_gone || true

# On the first start, the setup window is open. macOS would refuse to quit then.
open -n "$APP"; sleep 4
osascript -e "tell application id \"$ID\" to quit" || true
check "it quits with a sheet open" within 10 is_gone
pkill -x Encore || true

# A link from an iPhone, with the real download tools.
defaults write "$ID" sendFromPhone -bool true
open -n --env ENCORE_TEST_TOOLS=1 "$APP"
has_tools() { [[ $(find "$SUPPORT/Tools" -type f -perm +111 2>/dev/null | wc -l) -ge 4 ]]; }
check "the download tools are here" within 180 has_tools
sleep 4
NETWORK="$(route -n get default | awk '/interface:/ {print $2}')"
SITE="http://$(ipconfig getifaddr "$NETWORK"):$(defaults read "$ID" phonePort)"
PAGE="$SITE/$(defaults read "$ID" phoneSecret)/"
answers() { [[ "$(curl -s -o /dev/null -w '%{http_code}' "$2")" == "$1" ]]; }
check "the phone's page opens" answers 200 "$PAGE"
check "nothing answers without the code" answers 404 "$SITE/wrong/"
sudo safaridriver --enable
PHONE="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next(d["udid"] for system in sorted(devices, reverse=True) if "iOS" in system for d in devices[system] if d["name"].startswith("iPhone")))')"
xcrun simctl boot "$PHONE" || true
xcrun simctl bootstatus "$PHONE" -b > /dev/null 2>&1 || true
xcrun simctl openurl "$PHONE" "$PAGE" || true; sleep 20
safaridriver -p 4567 > "$WORK/driver.log" 2>&1 &
DRIVER=$!
within 90 curl -s -o /dev/null http://127.0.0.1:4567/status || true
send() { # a slow machine needs more than one try
  for _ in 1 2 3; do
    if python3 "$ROOT/scripts/iphone.py" http://127.0.0.1:4567 "$PAGE" "$FILM" "$OUT" "$PHONE"; then return 0; fi
    sleep 5
  done
  return 1
}
check "a link from an iPhone was saved" send
kill "$DRIVER" || true
photograph sent
count_saved() { curl -s "${PAGE}status" | python3 -c 'import json, sys; print(sum(i["state"] == "saved" for i in json.load(sys.stdin)["items"]))'; }
SAVED="$(count_saved)"
check "one from the Share menu arrives" curl -sf -F link="$OTHER_FILM" "${PAGE}audio"; echo
is_saved() { [[ "$(count_saved)" -gt "$SAVED" ]]; }
check "it was saved" within 60 is_saved
sleep 2; photograph saved; xcrun simctl openurl "$PHONE" "$PAGE" || true; sleep 15; xcrun simctl io "$PHONE" screenshot "$OUT/iphone-whole.png" || true
pkill -x Encore || true; within 10 is_gone || true

# The player, with a song and a film made on the spot. The Intel machines have no graphics chip for it.
if [[ "$(uname -m)" == arm64 ]]; then
  FFMPEG="$(find "$SUPPORT/Tools" -name ffmpeg -type f | head -1)"
  BEAT='mod(t,0.5)'
  SOUND="aevalsrc=0.7*exp(-$BEAT*14)*sin(2*PI*(50+60*exp(-$BEAT*40))*$BEAT)+0.2*sin(2*PI*110*t)+0.07*sin(2*PI*440*t)*(0.6+0.4*sin(3*t))+0.1*exp(-mod(t+0.25,0.5)*25)*(random(0)*2-1):d=45"
  "$FFMPEG" -loglevel error -y -f lavfi -i "${SOUND//,/\\,}" -i "$ROOT/Demo/c02.jpg" -map 0:a -map 1:v -c:a aac -c:v copy -disposition:v attached_pic "$WORK/song.m4a"
  "$FFMPEG" -loglevel error -y -loop 1 -framerate 30 -i "$ROOT/Demo/v1.jpg" -i "$WORK/song.m4a" -map 0:v -map 1:a -t 45 -vf "scale=1280:720,hue=h='20*sin(t)'" -c:v libx264 -pix_fmt yuv420p -c:a copy "$WORK/film.mp4"
  "$PROGRAM" --rehearse "$WORK/song.m4a" "$WORK/film.mp4" "$OUT" | while read -r word name rest; do
    echo "$word $name $rest"
    if [[ "$word" == SHOT ]]; then screencapture -x -o -l"$rest" "$OUT/$name.png" || true; touch "$OUT/$name.done"; fi
  done | tee "$WORK/player.log"
  rm -f "$OUT"/*.done
  heard() { grep -q "$1" "$WORK/player.log"; }
  check "a song plays" heard "HEARD song 4 scene=show playing=true"
  check "it plays on while the player is put away" heard "HEARD song hidden playing=true"
  check "it asks for an encore, and plays one" heard "HEARD song encore: scene=show playing=true"
  check "it fills the screen" heard "HEARD song in full screen: true"
  check "a film plays" heard "HEARD film 4 scene=show playing=true"
  check "it waits while the player is put away" heard "HEARD film hidden playing=false"
else
  say "skipped the player, this Mac has no graphics chip"
fi

# And away with it.
ENCORE_TEST_UNINSTALL=1 "$APP/Contents/MacOS/Encore" > /dev/null 2>&1 &
sleep 4; photograph uninstall
is_removed() { is_gone && [[ ! -e "$APP" && ! -e "$SUPPORT" && ! -e "$ICON" ]]; }
check "uninstalling leaves nothing behind" within 30 is_removed
sleep 3
has_no_settings() { ! defaults read "$ID" > /dev/null 2>&1; }
check "not even settings" has_no_settings
exit "$RESULT"
