#!/usr/bin/env bash
# Debug only: renders every main screen of a generated sample journal, light and dark, into a folder
# (default docs/design-review). Draws Dayleaf's own windows offscreen; posts no input events.
# Add --onboarding to render the onboarding pages too (that activates Dayleaf, so do it while
# holding the shared screen lock).
set -euo pipefail
source "$(dirname "$0")/common.sh"
OUT="$ROOT/docs/design-review"; EXTRA=()
for arg in "$@"; do
  case "$arg" in
    --onboarding) EXTRA+=(-DayleafSnapshotOnboarding) ;;
    *) OUT="$arg" ;;
  esac
done
APP="$DERIVED/Build/Products/Debug/Dayleaf.app"
[[ -d "$APP" ]] || { echo "Build first: script/build_and_run.sh --build-only" >&2; exit 1; }
# The sandboxed app writes into its container; copy the PNGs out afterwards.
CONTAINER_OUT="$HOME/Library/Containers/com.macloving.dayleaf/Data/tmp/DayleafSnapshots"
rm -rf "$CONTAINER_OUT"
pkill -x Dayleaf 2>/dev/null || true
open -g -n -W --stderr "$DERIVED/snapshots-stderr.log" "$APP" --args -DayleafFixtures -DayleafSnapshots "$CONTAINER_OUT" "${EXTRA[@]+"${EXTRA[@]}"}"
mkdir -p "$OUT"
cp -R "$CONTAINER_OUT"/. "$OUT"/
echo "Wrote $(find "$OUT" -name '*.png' | wc -l | tr -d ' ') screenshots to $OUT"
