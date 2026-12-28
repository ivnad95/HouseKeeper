#!/bin/zsh
# Runs Finder refusal checks in a development app against a temporary fixture.
# Usage: scripts/check-finder-refusal.sh [development-executable]
# Build first with scripts/bundle-dev.sh, or pass a debug executable from swift build.
set -euo pipefail
cd "${0:A:h}/.."
source scripts/lib/dev-app.zsh
if (( $# > 0 )); then
  EXE=${1:A}
  [[ -x $EXE ]] || { print -u2 "Executable not found: $EXE"; exit 1; }
else
  dev_app_require
  EXE="$PWD/$DEV_EXE"
fi

FIXTURE=$(mktemp -d /tmp/hk-finder-refusal.XXXXXX)
APP_PID=""
cleanup() {
  if [[ -n $APP_PID ]] && kill -0 $APP_PID 2>/dev/null; then
    kill $APP_PID 2>/dev/null || true
    for i in {1..50}; do kill -0 $APP_PID 2>/dev/null || break; sleep 0.1; done
    if kill -0 $APP_PID 2>/dev/null; then kill -KILL $APP_PID 2>/dev/null || true; fi
    wait $APP_PID 2>/dev/null || true
  fi
  if [[ $EXE == "$PWD/$DEV_EXE" ]]; then dev_app_unregister; fi
  rm -rf "$FIXTURE"
}
trap cleanup EXIT

mkdir -p "$FIXTURE/$HOME/Documents" "$FIXTURE/$HOME/Library" "$FIXTURE/Applications"
env HK_ROOT="$FIXTURE" HK_AUTOPILOT=integrations:refused-check HK_AUTOPILOT_TTL=60 "$EXE" 2> "$FIXTURE/check.log" &
APP_PID=$!
for i in {1..650}; do
  if ! kill -0 $APP_PID 2>/dev/null; then
    result=0
    wait $APP_PID || result=$?
    APP_PID=""
    cat "$FIXTURE/check.log" >&2
    if (( result == 0 )) && ! grep -q "Finder refusal check passed:" "$FIXTURE/check.log"; then
      print -u2 "Finder refusal check exited before completing"
      exit 1
    fi
    exit $result
  fi
  sleep 0.1
done
print -u2 "Finder refusal check timed out"
exit 1
