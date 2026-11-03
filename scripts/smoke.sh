#!/usr/bin/env bash
# Opens the Debug app the way Finder does and checks, on this Mac, what NookBar's skeleton must do:
#   1. after 5 s one process runs as a UIElement (no Dock icon) and has logged that it added its status item and that
#      NookBarScanner answered over XPC;
#   2. a second copy opened with `open -n` hands over: after 5 s only the first process runs, and it has logged that it
#      opened Settings (ADR-WS-2026-10-23-001);
#   3. a copy opened with -NookBarSecondCopy YES runs next to it, as Debug builds allow;
#   4. SIGTERM ends each copy within 2 s, and the first one has logged that it removed its status item;
#   5. a copy started with -NookBarRestartAfterLaunch YES presses Restart Now as Settings offers it: its process ends,
#      and within 30 s the restart helper has opened a new copy of this build that added its status item
#      (ADR-WS-2026-10-22-004).
# It opens nothing while another NookBar runs, because that copy would take the handover.
#   make smoke
set -euo pipefail
cd -P "$(dirname "$0")/.."

APP_ID="com.lucasvu-labs.nookbar"
BUNDLE="$PWD/build/DerivedData/Build/Products/Debug/NookBar.app"
EXECUTABLE="$BUNDLE/Contents/MacOS/NookBar"

fail() {
  echo "smoke: FAIL: $*" >&2
  exit 1
}
ok() { echo "smoke: ok: $*"; }

[[ -x "$EXECUTABLE" ]] || {
  echo "smoke: no Debug build at $BUNDLE; run make build" >&2
  exit 2
}
others="$(pgrep -f '/NookBar.app/Contents/MacOS/NookBar' | tr '\n' ' ' || true)"
[[ -z "$others" ]] || fail "NookBar already runs (pid ${others% }); quit it first (make kill quits the Debug build)"

# The running copies of this build, one pid per line, with or without launch arguments.
copies() { pgrep -f "^${EXECUTABLE}( |\$)" || true; }
count() { copies | grep -c . || true; }

# Waits up to $2 tenths of a second until $1 copies run.
wait_for_count() {
  local i
  for ((i = 0; i < $2; i++)); do
    [[ "$(count)" == "$1" ]] && return 0
    sleep 0.1
  done
  return 1
}

# Whether process $1 has logged a message containing $2 since the smoke test began. The unified log can lag behind
# the app, so this looks for up to 5 s.
logged() {
  local attempt
  for attempt in {1..10}; do
    /usr/bin/log show --start "$START" --style compact \
      --predicate "subsystem == \"$APP_ID\" AND processID == $1" 2>/dev/null | grep -qF "$2" && return 0
    sleep 0.5
  done
  return 1
}

# The type Launch Services records for process $1: a menu bar agent is a UIElement.
app_type() {
  local asn
  for asn in $(lsappinfo find bundleid="$APP_ID"); do
    if lsappinfo info -only pid "$asn" | grep -qw "pid = $1"; then
      lsappinfo info -only ApplicationType "$asn" | grep -o 'type="[^"]*"'
    fi
  done
}

# Whatever happens, no copy this test opened keeps running.
cleanup() {
  local pid
  for pid in $(copies); do kill -TERM "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT

START="$(date '+%Y-%m-%d %H:%M:%S')"

open -g -n "$BUNDLE"
sleep 5
[[ "$(count)" == 1 ]] || fail "expected one NookBar process after 5 s, found: $(copies | tr '\n' ' ')"
first="$(copies)"
[[ "$(app_type "$first")" == 'type="UIElement"' ]] || fail "process $first is not a UIElement: $(app_type "$first")"
logged "$first" "Added the status item" || fail "process $first did not log that it added its status item"
logged "$first" "answered" || fail "NookBarScanner did not answer process $first"
ok "one UIElement process ($first) added its status item, and NookBarScanner answered"

open -g -n "$BUNDLE"
sleep 5
[[ "$(copies)" == "$first" ]] || fail "after a second open, expected only $first, found: $(copies | tr '\n' ' ')"
logged "$first" "opened Settings" || fail "process $first did not log that it opened Settings"
ok "a second copy handed over to $first, which opened Settings"

open -g -n "$BUNDLE" --args -NookBarSecondCopy YES
wait_for_count 2 50 || fail "a copy started with -NookBarSecondCopy YES did not run next to $first"
second="$(copies | grep -vx "$first")"
ok "a copy started with -NookBarSecondCopy YES ($second) runs next to $first"
kill -TERM "$second"
wait_for_count 1 20 || fail "process $second did not quit within 2 s of SIGTERM"

kill -TERM "$first"
wait_for_count 0 20 || fail "process $first did not quit within 2 s of SIGTERM"
logged "$first" "Removed the status item" || fail "process $first did not log that it removed its status item"
ok "SIGTERM quit $first within 2 s, after it removed its status item"

# Started directly, so that its process ID is known; the restart helper opens the new copy the way Finder does.
"$EXECUTABLE" -NookBarRestartAfterLaunch YES >/dev/null 2>&1 &
restarting=$!
restarted=""
for ((i = 0; i < 300; i++)); do
  if ! kill -0 "$restarting" 2>/dev/null; then
    restarted="$(copies | head -n 1)"
    [[ -n "$restarted" ]] && break
  fi
  sleep 0.1
done
kill -0 "$restarting" 2>/dev/null && fail "process $restarting did not quit within 30 s of pressing Restart Now"
[[ -n "$restarted" ]] || fail "no new copy started within 30 s of process $restarting restarting"
logged "$restarting" "Restarting for a new interface language" || fail "process $restarting did not log its restart"
logged "$restarted" "Added the status item" || fail "the restarted copy $restarted did not log that it added its status item"
ok "Restart Now quit $restarting, and the new copy $restarted added its status item"
kill -TERM "$restarted"
wait_for_count 0 20 || fail "process $restarted did not quit within 2 s of SIGTERM"
echo "smoke: PASS"
