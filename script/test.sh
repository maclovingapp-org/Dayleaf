#!/usr/bin/env bash
# Runs Dayleaf's tests: the core package (Swift Testing) and the app-hosted editor tests.
# Neither drives the mouse or keyboard.
set -euo pipefail
source "$(dirname "$0")/common.sh"
echo "==> DayleafCore (swift test)"
heavy swift test --package-path "$ROOT/Packages/DayleafCore" --scratch-path "$DERIVED/core" 2>&1 \
  | grep -E "✔|✘|passed|failed|error" | tail -40
echo "==> Editor tests (xcodebuild test)"
LOG="$DERIVED/test.log"
# shellcheck disable=SC2046
if ! heavy xcodebuild test -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
    -derivedDataPath "$DERIVED" $(package_args) "${API_KEY_ARGS[@]}" -destination 'platform=macOS,arch=arm64' >"$LOG" 2>&1; then
  grep -E "error:|✘|failed" "$LOG" | tail -30 >&2
  echo "Tests failed. Full log: $LOG" >&2
  exit 1
fi
grep -E "✔|✘|Test run|passed|failed" "$LOG" | tail -20
