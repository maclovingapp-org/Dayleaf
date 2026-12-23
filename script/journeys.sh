#!/usr/bin/env bash
# Debug only: runs the brief's acceptance journeys in the real app with its own test library (never the
# real journal), through the app's code paths, without posting input events. Prints the report.
#   1  write entries with formatting and photos across days and journals; quit; relaunch; check
#   2  lock, unlock, change passphrase, recovery key (Touch ID needs a person)
#   3  import a Day One export, export to Markdown, compare
#   4  force quit while typing; only the last second may be lost
#   5  search, filters, On this day, printing, VoiceOver labels
set -euo pipefail
source "$(dirname "$0")/common.sh"
APP="$DERIVED/Build/Products/Debug/Dayleaf.app"
[[ -d "$APP" ]] || { echo "Build first: script/build_and_run.sh --build-only" >&2; exit 1; }
DIR="$HOME/Library/Containers/com.macloving.dayleaf/Data/tmp/DayleafJourney"
run() { open -g -n -W "$APP" --args -DayleafJourney "$@"; }
pkill -x Dayleaf 2>/dev/null || true
run write
cp "$ROOT/Packages/DayleafCore/Tests/DayleafCoreTests/Fixtures/DayOneExport.zip" "$DIR/"
run verify
cp "$DIR/report.txt" "$DERIVED/journeys-1235.txt"
# Journey 4: start typing, force quit (SIGKILL) after a few seconds, relaunch and compare.
open -g -n "$APP" --args -DayleafJourney type
sleep 9
pkill -9 -x Dayleaf
sleep 1
run typed
cat "$DERIVED/journeys-1235.txt"
grep -E "PASS|FAIL" "$DIR/report.txt" | tail -3
