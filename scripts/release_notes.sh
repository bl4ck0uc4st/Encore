#!/usr/bin/env bash
# Prints what CHANGELOG.md says about one version.
#   scripts/release_notes.sh 1.0.0
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${1:?usage: scripts/release_notes.sh <version>}"

NOTES="$(awk -v version="$VERSION" '
  /^## / { inside = ($2 == version); next }
  inside { print }
' "$ROOT/CHANGELOG.md" | sed -e '/./,$!d')"

if [[ -z "$NOTES" ]]; then
  echo "CHANGELOG.md has no section called \"## $VERSION\"." >&2
  exit 1
fi
echo "$NOTES"
