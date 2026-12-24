#!/bin/bash
# Runs the tests, and makes sure that every one of them had its turn.
#
#   scripts/test.sh                        all tests
#   scripts/test.sh --filter LiveTests     only some
set -eo pipefail
cd "$(dirname "$0")/.."

log="$(mktemp)"
trap 'rm -f "$log"' EXIT
swift test --disable-xctest "$@" 2>&1 | tee "$log"

# A test that ends the whole program looks like a success, because the program ended well.
if ! grep -q "Test run with .* passed" "$log"; then
  echo "error: The tests stopped before the last one." >&2
  exit 1
fi
