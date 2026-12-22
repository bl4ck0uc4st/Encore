#!/usr/bin/env bash
# Photographs every screen of a debug build with made-up content.
#   scripts/snapshots.sh <output folder>
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?output folder}"
ART="$(mktemp -d)"
mkdir -p "$OUT"
cp "$ROOT"/Demo/*.jpg "$ART/"
cp "$ROOT/Resources/AppIcon-1024.png" "$ART/"
swift build --package-path "$ROOT"
# Scroll bars and focus rings make noise in pictures.
defaults write -g AppleShowScrollBars -string WhenScrolling
BIN="$(swift build --package-path "$ROOT" --show-bin-path)/Encore"
"$BIN" --snapshots "$OUT" --artwork "$ART" | while read -r word name window; do
  if [[ "$word" == "MODE" || "$word" == "USING" ]]; then echo "$word $name $window"; fi
  if [[ "$word" == "SHOT" ]]; then
    screencapture -x -o -l"$window" "$OUT/$name.png" || echo "couldn't photograph $name"
    touch "$OUT/$name.done"
  fi
done
rm -f "$OUT"/*.done
ls -la "$OUT"
