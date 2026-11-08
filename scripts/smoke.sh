#!/usr/bin/env bash
# Opens the Debug app the way Finder does and checks, on this Mac, what NookBar must do:
#   1. after 5 s one process runs as a UIElement (no Dock icon), has logged that it added its status item and that
#      NookBarScanner answered over XPC, and its session.lock names it (DATA-06); its log shows a public marker and
#      hides a private canary (DIAG-04), unless this Mac logs private data, which a private control string shows; on
#      this first launch it opened the welcome window at step 1 and logged its permission states (ONB-01, PERM-02);
#   2. a second copy opened with `open -n` hands over: after 5 s only the first process runs, it has logged that it
#      opened Settings, read the Open at login status and kept its welcome window at step 1, no other copy opened a
#      welcome window, and the copy that handed over wrote nothing to the data folder (ADR-WS-2026-10-23-001, ONB-02);
#   3. a copy opened with -NookBarSecondCopy YES runs next to it, as Debug builds allow, and leaves the first copy's
#      session.lock alone;
#   4. SIGTERM ends each copy within 2 s; the first one has logged that it removed its status item, and its
#      session.lock is gone;
#   5. after kill -9, the next start logs that the previous session ended abnormally; after a normal quit it does not;
#   6. a copy started with -NookBarRestartAfterLaunch YES presses Restart Now as Settings offers it: its process ends,
#      and within 30 s the restart helper has opened a new copy of this build, in the same data folder, that added its
#      status item (ADR-WS-2026-10-22-004) and opened the welcome window at step 1 again, since quitting never finishes
#      the welcome (ONB-01);
#   7. no copy asked macOS for a permission or registered NookBar as a login item (PERM-01, LOGIN-02);
#   8. the first copy read the menu bar through NookBarScanner once launching ended, finding NookBar's icon by its
#      identifier when this Debug build holds the Accessibility grant and reading nothing when it does not, read it
#      again after the copy that handed over opened and quit, and after kill -9 of NookBarScanner the next scan, which
#      the -NookBarSecondCopy copy's launch brings, got its reply from a new NookBarScanner process (SCAN-01, SCAN-03,
#      SCAN-08); no copy wrote a data file besides settings.json and session.lock.
# Every copy after the first starts with -NookBarOnboarding skip (Debug only), but the one the restart helper opens.
# Every copy gets a data folder of its own under the temporary directory (-NookBarDataFolder, Debug only), and the
# real data folder must look the same before and after (DATA-07). The copies run under NookBar's bundle ID, so they read
# its real defaults, which must not change. It opens nothing while another NookBar runs, because that copy would take
# the handover. NOOKBAR_SMOKE_CANARY=public makes the first copy log its canary in public, as a
# mistake would, to see the redaction check fail.
#   make smoke
set -euo pipefail
cd -P "$(dirname "$0")/.."

APP_ID="com.lucasvu-labs.nookbar"
BUNDLE="$PWD/build/DerivedData/Build/Products/Debug/NookBar.app"
EXECUTABLE="$BUNDLE/Contents/MacOS/NookBar"
REAL_DATA="$HOME/Library/Application Support/$APP_ID"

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

DATA_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/nookbar-smoke.XXXXXX")"
DATA="$DATA_ROOT/data"
MARKER="marker$RANDOM$RANDOM"
CANARY="canary$RANDOM$RANDOM"
CONTROL="control$RANDOM$RANDOM"
CANARY_ARGS=(-NookBarLogMarker "$MARKER" -NookBarLogCanary "$CANARY" -NookBarLogControl "$CONTROL")
if [[ "${NOOKBAR_SMOKE_CANARY:-}" == public ]]; then CANARY_ARGS+=(-NookBarLogCanaryPublic YES); fi

# The real data folder's listing, names, modes and times, or "absent".
real_listing() { ls -laT "$REAL_DATA" 2>/dev/null || echo absent; }
REAL_BEFORE="$(real_listing)"
# A hash of NookBar's real defaults, as scripts/snapshots.sh takes it.
defaults_hash() { { defaults export "$APP_ID" - 2>/dev/null || true; } | shasum | cut -d ' ' -f 1; }
DEFAULTS_BEFORE="$(defaults_hash)"

# The running copies of this build, one pid per line, with or without launch arguments.
copies() { pgrep -f "^${EXECUTABLE}( |\$)" || true; }
count() { copies | grep -c . || true; }

# How many lines of any copy's log since the smoke test began contain $1; grep counts, so `log show` never ends on a
# closed pipe.
log_count() {
  /usr/bin/log show --start "$START" --style compact --predicate "subsystem == \"$APP_ID\"" 2>/dev/null |
    grep -cF "$1" || true
}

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
# the app, so this looks for up to 5 s. grep counts instead of stopping at the first match, so that `log show` never
# ends on a closed pipe, which pipefail would turn into "not logged".
logged() {
  local attempt found
  for attempt in {1..10}; do
    found="$(/usr/bin/log show --start "$START" --style compact \
      --predicate "subsystem == \"$APP_ID\" AND processID == $1" 2>/dev/null | grep -cF "$2" || true)"
    ((found > 0)) && return 0
    sleep 0.5
  done
  return 1
}

# The last line process $1 has logged since the smoke test began that contains $2, or nothing.
log_text() {
  /usr/bin/log show --start "$START" --style compact \
    --predicate "subsystem == \"$APP_ID\" AND processID == $1" 2>/dev/null | grep -F "$2" | tail -n 1 || true
}

# How many lines process $1 has logged since the smoke test began that contain $2.
pid_log_count() {
  /usr/bin/log show --start "$START" --style compact \
    --predicate "subsystem == \"$APP_ID\" AND processID == $1" 2>/dev/null | grep -cF "$2" || true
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

# The process ID session.lock names, or nothing.
lock_pid() {
  python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["processIdentifier"])' \
    "$DATA/session.lock" 2>/dev/null || true
}

# Opens a copy of the Debug build with the smoke test's data folder and waits until it has added its status item;
# prints its pid. Extra arguments go to the app.
start_copy() {
  local before pid
  before="$(copies | tr '\n' ' ')"
  open -g -n "$BUNDLE" --args -NookBarDataFolder "$DATA" -NookBarOnboarding skip "$@"
  for ((i = 0; i < 100; i++)); do
    pid="$(copies | grep -vxF -f <(tr ' ' '\n' <<<"$before" | grep .) || true)"
    [[ -n "$pid" ]] && break
    sleep 0.1
  done
  [[ -n "$pid" ]] || fail "no new copy started within 10 s"
  logged "$pid" "Added the status item" || fail "process $pid did not log that it added its status item"
  echo "$pid"
}

# Whatever happens, no copy this test opened keeps running, and its data folder goes.
cleanup() {
  local pid
  for pid in $(copies); do kill -TERM "$pid" 2>/dev/null || true; done
  rm -rf "$DATA_ROOT"
}
trap cleanup EXIT

START="$(date '+%Y-%m-%d %H:%M:%S')"

open -g -n "$BUNDLE" --args -NookBarDataFolder "$DATA" "${CANARY_ARGS[@]}"
sleep 5
[[ "$(count)" == 1 ]] || fail "expected one NookBar process after 5 s, found: $(copies | tr '\n' ' ')"
first="$(copies)"
[[ "$(app_type "$first")" == 'type="UIElement"' ]] || fail "process $first is not a UIElement: $(app_type "$first")"
logged "$first" "Added the status item" || fail "process $first did not log that it added its status item"
logged "$first" "answered" || fail "NookBarScanner did not answer process $first"
[[ "$(lock_pid)" == "$first" ]] || fail "session.lock does not name process $first: '$(lock_pid)'"
ok "one UIElement process ($first) added its status item, NookBarScanner answered, and session.lock names it"
logged "$first" "Showed the welcome window at step 1 of 4" ||
  fail "process $first did not open the welcome window at step 1 on a first launch"
logged "$first" "Permission accessibility is" || fail "process $first did not log the state of Accessibility"
logged "$first" "Permission screen-recording is" || fail "process $first did not log the state of Screen Recording"
ok "on its first launch $first opened the welcome window at step 1 and logged its permission states"

logged "$first" "Scan launch:" || fail "process $first did not read the menu bar once launching ended"
scan_line="$(log_text "$first" "Scan launch:")"
if grep -qF "scanner trusted" <<<"$scan_line"; then
  grep -qF ", 1 NookBar's" <<<"$scan_line" ||
    fail "process $first did not find NookBar's icon by its identifier: ${scan_line#*Scan launch: }"
  ok "process $first read the menu bar through NookBarScanner and found NookBar's icon: ${scan_line#*Scan launch: }"
else
  grep -qF ": 0 items" <<<"$scan_line" || fail "an untrusted NookBarScanner read items: ${scan_line#*Scan launch: }"
  ok "process $first asked NookBarScanner, which is not trusted for Accessibility here and read nothing"
fi

logged "$first" "$MARKER" || fail "process $first did not log the public marker of the redaction check"
check="$(/usr/bin/log show --start "$START" --style compact \
  --predicate "subsystem == \"$APP_ID\" AND processID == $first" 2>/dev/null | grep -F "$MARKER" || true)"
if grep -qF "$CONTROL" <<<"$check"; then
  echo "smoke: skip: this Mac logs private data, so the log shows every private value and redaction cannot be checked"
elif grep -qF "$CANARY" <<<"$check"; then
  fail "the log of process $first shows its private canary"
else
  ok "the log shows the public marker and redacts the private canary"
fi

names_before="$(ls -A "$DATA")"
open -g -n "$BUNDLE" --args -NookBarDataFolder "$DATA"
sleep 5
[[ "$(copies)" == "$first" ]] || fail "after a second open, expected only $first, found: $(copies | tr '\n' ' ')"
logged "$first" "opened Settings" || fail "process $first did not log that it opened Settings"
logged "$first" "the welcome window stays open at step 1" ||
  fail "process $first did not keep its welcome window at step 1 when another copy asked for Settings"
logged "$first" "Open at login status:" || fail "process $first did not read the Open at login status for Settings"
[[ "$(log_count "Showed the welcome window")" == 1 ]] ||
  fail "a copy other than $first opened a welcome window: $(log_count "Showed the welcome window") in all"
[[ "$(ls -A "$DATA")" == "$names_before" && "$(lock_pid)" == "$first" ]] \
  || fail "the copy that handed over wrote to the data folder: $(ls -A "$DATA" | tr '\n' ' ')"
ok "a second copy handed over to $first, which opened Settings and kept its welcome window at step 1, and wrote nothing"
logged "$first" "Scan apps-" || fail "process $first did not read the menu bar again after another copy opened and quit"
ok "process $first read the menu bar again after the copy that handed over opened and quit"

SCANNER="$BUNDLE/Contents/XPCServices/NookBarScanner.xpc/Contents/MacOS/NookBarScanner"
killed="$(pgrep -f "^$SCANNER" | tr '\n' ' ' || true)"
killed="${killed% }"
[[ -n "${killed// /}" ]] || fail "no NookBarScanner process runs for process $first"
scans_before="$(pid_log_count "$first" "] Scan ")"
# shellcheck disable=SC2086 # one or more process IDs
kill -KILL $killed

open -g -n "$BUNDLE" --args -NookBarSecondCopy YES -NookBarDataFolder "$DATA" -NookBarOnboarding skip
wait_for_count 2 50 || fail "a copy started with -NookBarSecondCopy YES did not run next to $first"
second="$(copies | grep -vx "$first")"
logged "$second" "Added the status item" || fail "process $second did not log that it added its status item"
for ((i = 0; i < 50; i++)); do
  (($(pid_log_count "$first" "] Scan ") > scans_before)) && break
  sleep 0.2
done
(($(pid_log_count "$first" "] Scan ") > scans_before)) ||
  fail "process $first read nothing after kill -9 of NookBarScanner ($killed) and the next copy's launch"
for pid in $killed; do
  pgrep -f "^$SCANNER" | grep -qx "$pid" && fail "NookBarScanner $pid still runs after kill -9"
done
ok "after kill -9 of NookBarScanner ($killed), the next scan of $first got its reply from a new NookBarScanner"
logged "$second" "ended abnormally" && fail "process $second took the session.lock of $first for an unclean end"
kill -TERM "$second"
wait_for_count 1 20 || fail "process $second did not quit within 2 s of SIGTERM"
[[ "$(lock_pid)" == "$first" ]] || fail "process $second removed or replaced the session.lock of $first"
ok "a copy started with -NookBarSecondCopy YES ($second) ran next to $first and left its session.lock alone"

kill -TERM "$first"
wait_for_count 0 20 || fail "process $first did not quit within 2 s of SIGTERM"
logged "$first" "Removed the status item" || fail "process $first did not log that it removed its status item"
[[ ! -e "$DATA/session.lock" ]] || fail "session.lock is still there after process $first quit"
ok "SIGTERM quit $first within 2 s, after it removed its status item and session.lock"

crashed="$(start_copy)"
kill -KILL "$crashed"
wait_for_count 0 20 || fail "process $crashed did not end after kill -9"
[[ -e "$DATA/session.lock" ]] || fail "kill -9 of process $crashed left no session.lock"
after="$(start_copy)"
logged "$after" "ended abnormally" || fail "process $after did not log that the previous session ended abnormally"
kill -TERM "$after"
wait_for_count 0 20 || fail "process $after did not quit within 2 s of SIGTERM"
clean="$(start_copy)"
logged "$clean" "ended abnormally" && fail "process $clean logged an unclean session after a normal quit"
kill -TERM "$clean"
wait_for_count 0 20 || fail "process $clean did not quit within 2 s of SIGTERM"
ok "after kill -9 of $crashed, $after logged an unclean session; after its normal quit, $clean did not"

# Started directly, so that its process ID is known; the restart helper opens the new copy the way Finder does.
"$EXECUTABLE" -NookBarRestartAfterLaunch YES -NookBarDataFolder "$DATA" -NookBarOnboarding skip >/dev/null 2>&1 &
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
[[ "$(lock_pid)" == "$restarted" ]] || fail "the restarted copy $restarted did not use the smoke test's data folder"
logged "$restarted" "Showed the welcome window at step 1 of 4" ||
  fail "the restarted copy $restarted did not open the welcome window again, as if quitting had finished it"
ok "Restart Now quit $restarting, and the new copy $restarted added its status item in the same data folder and opened the welcome window at step 1 again"
kill -TERM "$restarted"
wait_for_count 0 20 || fail "process $restarted did not quit within 2 s of SIGTERM"

[[ "$(log_count "Asked macOS for")" == 0 ]] || fail "a copy asked macOS for a permission without a press of Allow…"
[[ "$(log_count "Registered NookBar as a login item")" == 0 && "$(log_count "register NookBar as a login item")" == 0 ]] ||
  fail "a copy registered NookBar as a login item, or tried to, without the user's action"
ok "no copy asked macOS for a permission or registered NookBar as a login item"

written="$(ls -A "$DATA" | grep -vxE 'settings\.json|session\.lock' | tr '\n' ' ' || true)"
[[ -z "${written// /}" ]] || fail "a copy wrote a data file besides settings.json and session.lock: $written"
ok "no copy wrote a data file besides settings.json and session.lock"

[[ "$(real_listing)" == "$REAL_BEFORE" ]] || fail "the real data folder changed during the smoke test"
[[ "$(defaults_hash)" == "$DEFAULTS_BEFORE" ]] || fail "NookBar's real defaults changed during the smoke test"
ok "the real data folder and NookBar's defaults are as they were"
echo "smoke: PASS"
