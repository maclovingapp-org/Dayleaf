#!/usr/bin/env bash
# Builds Dayleaf and launches the real .app bundle.
#
# Usage: script/build_and_run.sh [--release] [--fixtures] [--build-only]
#   --release     build the Release configuration
#   --fixtures    (Debug) open a generated sample journal in a temporary folder; never touches real data
#   --build-only  build without launching
set -euo pipefail
source "$(dirname "$0")/common.sh"
CONFIG=Debug LAUNCH=1 ARGS=()
for arg in "$@"; do
  case "$arg" in
    --release) CONFIG=Release ;;
    --fixtures) ARGS+=(-DayleafFixtures) ;;
    --build-only) LAUNCH=0 ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 64 ;;
  esac
done
command -v xcodegen >/dev/null && (cd "$ROOT" && xcodegen generate --quiet)
LOG="$DERIVED/build-$CONFIG.log"
mkdir -p "$DERIVED"
# shellcheck disable=SC2046
if ! heavy xcodebuild build -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIG" \
    -derivedDataPath "$DERIVED" $(package_args) "${API_KEY_ARGS[@]}" >"$LOG" 2>&1; then
  grep -E "error:|warning:" "$LOG" | sort -u | tail -30 >&2
  echo "Build failed. Full log: $LOG" >&2
  exit 1
fi
grep -E "warning:" "$LOG" | grep -v "appintentsmetadataprocessor" | sort -u | tail -20 || true
APP="$DERIVED/Build/Products/$CONFIG/Dayleaf.app"
echo "Built $APP"
if [[ $LAUNCH -eq 1 ]]; then
  pkill -x Dayleaf 2>/dev/null || true
  open -n "$APP" --args "${ARGS[@]+"${ARGS[@]}"}"
fi
