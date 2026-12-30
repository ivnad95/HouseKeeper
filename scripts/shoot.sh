#!/bin/zsh
# Launches the development app (build/dev/Housekeeper Dev.app, from scripts/bundle-dev.sh; release builds have no
# autopilot) with an autopilot step and captures its window into docs/screens/. Afterwards the dev app is removed from
# LaunchServices again (scripts/lib/dev-app.zsh), so screenshot runs leave no registered app behind.
# Usage: scripts/shoot.sh <name> <autopilot-step> [VAR=value ...]
#   HK_FIXTURE   fixture root (default /tmp/hk-fixture); pass HK_ROOT= for a read-only real-Mac scan
#   SHOT_DELAY   seconds before the first capture (default 4)
#   PICK         largest (main window, default) | smallest (e.g. Settings) | panel (menu-bar stand-in); set it
#                in the script's environment (PICK=panel scripts/shoot.sh …): VAR=value arguments go to the app
#   EXTRA_SHOTS  "name:seconds name2:seconds" extra captures later in the same run
# Catalog:
#   scripts/shoot.sh --list                 list the catalog without launching the app
#   scripts/shoot.sh --all [VAR=value ...]  capture every catalog entry into docs/screens/premium/
#   scripts/shoot.sh --screen <name> [...]  capture one catalog entry
#   SHOT_DIR        output directory (relative to the current directory); catalog captures always use a fixture
# A global lock keeps one Housekeeper window on screen at a time (parallel worktrees share the screen).
set -euo pipefail
CALLER_PWD=$PWD
SELF=${0:A}
cd "${0:A:h}/.."

# name|autopilot step|window|environment. None of these steps moves or deletes files.
# onboarding-access uses a separate temporary fixture in which Full Disk Access probes are unreadable.
catalog=(
  'home|home|largest|'
  'shell-expanded|home|largest|HK_SIDEBAR=expanded'
  'shell-minimum|home|largest|HK_WINDOW=min'
  'utilities|utilities|largest|'
  'overview-landing|smartCare:landing|largest|'
  'overview-scanning|smartCare:scanning|largest|'
  'overview-results|smartCare:results|largest|'
  'overview-review|smartCare:review|largest|'
  'overview-confirm|smartCare:confirm|largest|'
  'reclaim-landing|module:cleanup|largest|'
  'reclaim-scanning|scanning|largest|'
  'reclaim-results|results|largest|'
  'reclaim-review|review|largest|'
  'reclaim-projects|review|largest|HK_AUTOPILOT_CATEGORY=projectDependencies'
  'reclaim-confirm|confirm|largest|'
  'storage-landing|spaceLens:landing|largest|'
  'storage-scanning|spaceLens:scanning|largest|'
  'storage-map|spaceLens:map|largest|'
  'storage-drill|spaceLens:drill|largest|'
  'storage-stopped|spaceLens:stopped|largest|'
  'storage-unreadable|spaceLens:unreadable|largest|'
  'files-landing|myClutter:landing|largest|'
  'files-scanning|myClutter:scanning|largest|'
  'files-results|myClutter:results|largest|'
  'files-duplicates|myClutter:duplicates|largest|'
  'files-confirm|myClutter:confirm|largest|'
  'files-empty|myClutter:empty|largest|'
  'apps-list|applications:list|largest|'
  'apps-uninstall-confirm|applications:confirm|largest|'
  'apps-updates|applications:updatesIntro|largest|'
  'apps-leftovers|applications:leftovers|largest|'
  'resources-landing|performance:landing|largest|'
  'resources-tasks|performance:tasks|largest|'
  'resources-startup|performance:startup|largest|'
  'resources-login|performance:login-loading|largest|'
  'privacy-landing|protection:landing|largest|'
  'privacy-results|protection:privacy|largest|'
  'privacy-confirm|protection:confirm|largest|'
  'privacy-permissions|protection:permissions|largest|'
  'onboarding-access|home|largest|'
  'recovery-history|history:open|largest|'
  'recovery-bin|history:trash|largest|'
  'settings-general|settings|largest|HK_SETTINGS_TAB=general'
  'settings-scanning|settings|largest|HK_SETTINGS_TAB=scanning'
  'settings-notifications|settings|largest|HK_SETTINGS_TAB=notifications'
  'settings-menu|settings|largest|HK_SETTINGS_TAB=menu'
  'settings-ignore|settings|largest|HK_SETTINGS_TAB=ignore'
  'settings-updates|settings|largest|HK_SETTINGS_TAB=updates'
  'settings-helper|settings|largest|HK_SETTINGS_TAB=general HK_HELPER_REVEAL=1'
  'pro-settings|settings|largest|HK_SETTINGS_TAB=pro'
  'menu-bar|companion:panel-standin|panel|'
  'menu-bar-found|companion:panel-standin:found|panel|'
  'menu-bar-confirm|companion:panel-standin:clean|panel|'
  'menu-bar-drives|companion:panel-standin:drives-tab|panel|'
  'empty-bin-confirm|emptyTrash|largest|'
)

if [[ $# -gt 0 && ( $1 == --list || $1 == --all || $1 == --screen ) ]]; then
  mode=$1; shift
  wanted=""
  if [[ $mode == --screen ]]; then
    [[ $# -gt 0 ]] || { print -u2 "shoot.sh: --screen needs a catalog name"; exit 2; }
    wanted=$1; shift
  fi
  if [[ $mode == --list ]]; then
    print -r -- "name|step|window|environment"
    print -rl -- "${catalog[@]}"
    exit 0
  fi
  fixture=${HK_FIXTURE:-/tmp/hk-fixture}
  [[ $fixture == /* ]] || fixture=$CALLER_PWD/$fixture
  [[ -d $fixture ]] || { print -u2 "shoot.sh: fixture folder $fixture does not exist"; exit 2; }
  for arg in "$@"; do
    if [[ $arg == HK_ROOT=* || $arg == HK_AUTOPILOT=* ]]; then
      print -u2 "shoot.sh: catalog captures use HK_FIXTURE and the catalog's own steps"
      exit 2
    fi
  done
  out=${SHOT_DIR:-$PWD/docs/screens/premium}
  [[ $out == /* ]] || out=$CALLER_PWD/$out
  found=0
  for entry in "${catalog[@]}"; do
    fields=("${(@ps:|:)entry}")
    name=$fields[1]
    if [[ $mode == --screen && $name != $wanted ]]; then continue; fi
    found=1
    extra=(${=fields[4]:-})
    if [[ $name == onboarding-access ]]; then
      (
        access_fixture=$(mktemp -d /tmp/hk-onboarding.XXXXXX)
        probe="$access_fixture/Library/Application Support/com.apple.TCC/TCC.db"
        trap 'chmod u+rw "$probe" 2>/dev/null || true; rm -rf "$access_fixture"' EXIT
        trap 'exit 130' INT
        trap 'exit 143' TERM
        mkdir -p "${probe:h}" "$access_fixture$HOME"
        : > "$probe"
        chmod 000 "$probe"
        if [[ -r $probe ]]; then
          print -u2 "shoot.sh: cannot create an unreadable access probe for this user"
          exit 1
        fi
        env PICK=$fields[3] SHOT_DIR=$out HK_FIXTURE=$access_fixture \
          /bin/zsh "$SELF" "$name" "$fields[2]" "${extra[@]}" "$@" HK_ROOT="$access_fixture"
      )
      continue
    fi
    env PICK=$fields[3] SHOT_DIR=$out HK_FIXTURE=$fixture \
      /bin/zsh "$SELF" "$name" "$fields[2]" "${extra[@]}" "$@" HK_ROOT="$fixture"
  done
  (( found )) || { print -u2 "shoot.sh: unknown catalog screen $wanted; see --list"; exit 2; }
  exit 0
fi

if [[ $# -lt 2 ]]; then
  print -u2 "usage: scripts/shoot.sh <name> <autopilot-step> [VAR=value ...]"
  print -u2 "       scripts/shoot.sh --list | --all [VAR=value ...] | --screen <name> [VAR=value ...]"
  exit 2
fi
source scripts/lib/dev-app.zsh
dev_app_require
NAME=$1 STEP=$2; shift 2
LOCK=/tmp/hk-shoot.lock
for i in {1..900}; do
  if mkdir $LOCK 2>/dev/null; then echo $$ > $LOCK/pid; break; fi
  owner=$(cat $LOCK/pid 2>/dev/null || true)
  if [[ -n $owner ]] && ! kill -0 $owner 2>/dev/null; then rm -rf $LOCK; continue; fi   # stale lock
  (( i == 900 )) && { print -u2 "shoot.sh: lock busy for 15 min"; exit 1; }
  sleep 1
done
APP_PID=""
cleanup() {
  if [[ -n $APP_PID ]] && kill $APP_PID 2>/dev/null; then
    for i in {1..50}; do kill -0 $APP_PID 2>/dev/null || break; sleep 0.1; done   # it puts fixture moves back first
  fi
  dev_app_unregister
  rm -rf $LOCK
}
trap cleanup EXIT

env HK_ROOT=${HK_FIXTURE:-/tmp/hk-fixture} HK_AUTOPILOT="$STEP" "$@" "$DEV_EXE" >/dev/null 2>&1 &
APP_PID=$!
capture() {
  # Launch Services may re-parent an app opened from the executable. Resolve the actual
  # process for this dev bundle rather than selecting a same-named release app window.
  # macOS preserves a relative executable path in ps, so match the bundle, not $PWD/$DEV_EXE.
  local pid id attempt process_pattern
  process_pattern="(^|/)build/dev/Housekeeper Dev[.]app/Contents/MacOS/Housekeeper$"
  for attempt in {1..150}; do
    pid=$(pgrep -f "$process_pattern" | tail -n 1)
    [[ -n $pid ]] && break
    kill -0 $APP_PID 2>/dev/null || break
    sleep 0.1
  done
  [[ -n $pid ]] || { print -u2 "no Housekeeper Dev process (launcher pid $APP_PID)"; return 1; }
  for attempt in {1..150}; do
    id=$(build/window-id "$pid" 0 ${PICK:-largest}) && break
    id=""
    kill -0 $APP_PID 2>/dev/null || break
    sleep 0.1
  done
  [[ -n $id ]] || { print -u2 "no window for Housekeeper Dev pid $pid"; return 1; }
  screencapture -o -x -l "$id" "$OUTPUT_DIR/$1.png" && echo "$OUTPUT_DIR/$1.png"
}
OUTPUT_DIR=docs/screens
if [[ -n ${SHOT_DIR:-} ]]; then
  OUTPUT_DIR=$SHOT_DIR
  [[ $OUTPUT_DIR == /* ]] || OUTPUT_DIR=$CALLER_PWD/$OUTPUT_DIR
fi
mkdir -p "$OUTPUT_DIR"
[[ -x build/window-id ]] || { mkdir -p build && swiftc -O -o build/window-id scripts/window-id.swift; }
sleep ${SHOT_DELAY:-4}
# `|| exit 1`, not plain errexit: when a *function* fails under `set -e`, zsh exits without running the EXIT trap,
# which left the app running (and registered) after a missed window on 2026-10-20.
capture "$NAME" || exit 1
elapsed=${SHOT_DELAY:-4}
for extra in ${=EXTRA_SHOTS:-}; do
  sleep $(( ${extra#*:} - elapsed )); elapsed=${extra#*:}
  capture "${extra%%:*}" || exit 1
done
