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
#      SCAN-08); no copy wrote a data file besides settings.json and session.lock;
#   9. the first copy placed its six items, the five that order the zones left to right (the always-hidden divider and
#      extension, either way round, then the hidden pair, then the icon) and the hidden pair's filler wherever macOS
#      put it (a copy that records its drags never moves it between the pair; R4 of SPEC-FURL-2026-11-24-004), its
#      complete launch reading found its six items and no item of another app left of its dividers (it stops with
#      exit 2 when NookBarScanner is not trusted, since that check needs the reading), no menu was open at launch, and
#      with no zone collapsed yet it kept every zone shown (slice 4, R1, R6, INV5);
#  10. a copy started with -NookBarCollapseAfterLaunch YES collapses both zones; after kill -9 the next copy keeps
#      every zone shown, marks the layout unsettled, and its launch reading finds six items of NookBar's and the same
#      items of other apps as the first copy's (HIDE-17, R8); SIGHUP and SIGINT quit the copies they reach within 2 s
#      with their six items removed and session.lock gone (HIDE-16, R7);
#  11. a copy that collapsed and quit normally is followed by one that collapses back as saved, with the right item of
#      the hidden pair against the icon and its left item out of view on a 2560 pt main display (R3, R7, R8), or, with
#      two displays of different widths, the spanning pair (SPEC-FURL-2026-11-22-002), its right item against the icon
#      on the widest display and its divider maybe set aside on a narrower one; the copy
#      that quit wrote the record of the display that shows its icon, by that display's UUID, with its zones collapsed,
#      and the next copy collapses back as that record says though zonesAtQuit, set to every zone shown in between,
#      says otherwise, and logs the displays it knows in numbers (slice 10, R3, R4.d, R7); with Show Hidden items on a
#      display with room on again, the copy after it holds Hidden shown at its restore on a display with room, saying
#      why, or collapses it as saved on one without, and writes no hold into the record (R1.a, R7.a of
#      SPEC-FURL-2026-11-20-003);
#  12. AppKit never logged "attempt to set length" in any copy (HIDE-31);
#  13. every copy that added its status item, the restarted one included, logged that its drags are recorded, not
#      posted (-NookBarDrags record, Debug only), and no copy logged a posted drag (slice 5, R7, INV4);
#  14. the first copy, with every zone shown, saved the layout as Everyday in profiles.json (mode 0600, schemaVersion 1)
#      once the bar had been the same for 25 s, and logged NookBar's items as Accessibility frames them; after kill -9
#      the next copy found the bar as saved and cleared the unsettled layout (R3, R4, Q15);
#  15. a copy in a data folder of its own whose layout.json holds a spacer, a group and a widget makes all three after
#      its six items, its launch reading names them NookBar's own when the menu bar has room for them, SIGTERM removes
#      all 9 items, and it leaves layout.json as it was; no copy posted a delegated click (slice 6, R5, BAR-16, INV5);
#  16. a copy in a data folder of its own started with -NookBarHotkeyBench 30 (Debug only) sends itself 30 synthetic
#      presses of Quick Search's shortcut, then 30 of a shortcut for Hidden that only the bench holds, to its own event
#      target: Quick Search opened as the key window while another app stayed frontmost, each action's p95 from the
#      event's time stamp to its effect is 40 ms or less, a missing summary fails, the query it typed never reached the
#      log, and SIGTERM logs each action's summary as it quits (slice 7, R1, R7, R9);
#  17. a copy in a data folder of its own whose profiles.json holds Everyday in use and a locked profile named with a
#      canary, and whose settings.json gives that profile and Focus Mode shortcuts, started with -NookBarHotkeyBench
#      profiles (Debug only), presses each once through its own event target: Carbon registered both from the file, the
#      copy records its drags so both are refused (PROF-09), the log says so in case names, no log line holds the
#      profile's name, profiles.json is byte for byte as it was, and settings.json holds no mode and no profile to
#      return to (slice 8, R2, R6, R8, R9);
#  18. a copy in a data folder of its own whose rules.json holds four rules named with a canary: a time window that
#      holds now and shows Hidden until it ends, a shell rule with no approval whose command would make a file, a
#      Wi-Fi rule for a canary network, and an AppleScript rule with no approval for a canary app and script: the window
#      fires and holds Hidden, the shell and AppleScript rules are skipped as not approved, so no process runs and
#      Automation is never read or asked, the Wi-Fi rule waits for Location with no prompt, rule-log.json is 0600 with
#      schemaVersion 1, no canary, command or script reaches the log or rule-log.json, and SIGTERM ends the hold
#      (slice 9, R4, R6, R7, R8; R1.c, R6 of SPEC-FURL-2026-11-10-006);
#  19. with "Keep items right of the notch" on, a copy whose Mac has a display with a notch checks its launch
#      reading for Visible items that leave its icon no room right of the notch and, as it records its drags, moves
#      none and says why; with no notch
#      it checks nothing; and no copy's log holds the UUID of the display that shows the icon (slice 10, R2, R7);
#  20. a copy in a data folder of its own whose settings.json holds a style (a solid fill, a border and the shadow)
#      puts one overlay on every display whose menu bar shows, behind that display's menu bar window, and logs no
#      overlay covering a menu bar; SIGTERM closes them as it quits; another such copy is killed with kill -9, and the
#      next copy, with no style, counts no window of a NookBar at the menu level (slice 11, R1, R2, R7, R9, INV1).
# A copy's launch reading, which steps 9, 10, 11 and 15 check, is its launch scan when that is complete, or else the
# retry NookBar logs right after a launch scan that NookBarScanner's 500 ms deadline cut short, or in which
# an app timed out, when that one is complete; with neither complete, it is the launch scan, which step 9 fails
# (scripts/launch-reading.sh, SPEC-FURL-2026-11-20-004, SPEC-FURL-2026-11-22-005). Step 11's copy collapses its zones
# only after that reading: NookBar ends the launch with the retry of such a launch scan (R9 of SPEC-FURL-2026-11-20-003).
# Every copy after the first starts with -NookBarOnboarding skip (Debug only), but the one the restart helper opens.
# Every copy starts with -NookBarDrags record (Debug only), so that no copy posts an event at another app's item.
# Every copy gets a data folder of its own under the temporary directory (-NookBarDataFolder, Debug only), and the
# real data folder must look the same before and after (DATA-07). The copies run under NookBar's bundle ID, so they read
# its real defaults, which must not change. It first takes the run lock (scripts/run-lock.sh), and stops with exit 2,
# naming the holder, while smoke, snapshots, measure or probes runs from any checkout. Then, while another NookBar of
# any build runs, it stops with exit 2 and names it before it opens anything, since that copy would take the handover.
# It counts processes named NookBar (pgrep -x matches the last part of argv[0]), so a build, codesign or a shell that
# only names NookBar's path does not stop it. NOOKBAR_SMOKE_CANARY=public makes the first copy log its canary in
# public, as a mistake would, to see the redaction check fail.
# The checks that no copy posted a drag or a delegated click, asked for a permission or registered a login item, and
# that only the first copy opened a welcome window, count the lines of processes named NookBar alone: NookBar's tests
# log some of the same lines under its subsystem, from xctest or swiftpm-testing-helper, and another session may run
# them meanwhile. Smoke fails when the log names no copy NookBar, since those checks would then count nothing.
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
# shellcheck source=scripts/run-lock.sh
source scripts/run-lock.sh
# shellcheck source=scripts/launch-reading.sh
source scripts/launch-reading.sh
take_run_lock smoke
# Any other NookBar, of any build, would take the handover: stop before opening anything (see above).
others="$(pgrep -x NookBar | tr '\n' ' ' || true)"
[[ -z "$others" ]] || {
  echo "smoke: NookBar already runs (pid ${others% }); quit it first (make kill quits the Debug build)" >&2
  exit 2
}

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
# The two system spacing keys, at any host and the current host (R3.b of slice 13): smoke only reads them.
spacing_hash() {
  local key
  for key in NSStatusItemSpacing NSStatusItemSelectionPadding; do
    defaults read -g "$key" 2>/dev/null || echo unset
    defaults -currentHost read -g "$key" 2>/dev/null || echo unset
  done | shasum | cut -d ' ' -f 1
}
SPACING_BEFORE="$(spacing_hash)"

# The running copies of this build, one pid per line, with or without launch arguments.
copies() { pgrep -f "^${EXECUTABLE}( |\$)" || true; }
count() { copies | grep -c . || true; }

# How many lines that any process has logged under NookBar's subsystem since the smoke test began contain $1, for a
# canary no other process can know, such as the query typed into Quick Search; what a copy logged is counted with
# copy_log_count. grep counts, so `log show` never ends on a closed pipe.
log_count() {
  /usr/bin/log show --start "$START" --style compact --predicate "subsystem == \"$APP_ID\"" 2>/dev/null |
    grep -cF "$1" || true
}

# How many lines of any copy's log since the smoke test began contain $1: the lines of processes named NookBar alone,
# as in the "attempt to set length" check. NookBar's tests log some of the same lines under its subsystem (posted
# drags and clicks, permission requests) from xctest or swiftpm-testing-helper, and another session may run them while
# smoke runs. The unified log names a process after its executable's file, not after its argv[0].
copy_log_count() {
  /usr/bin/log show --start "$START" --style compact \
    --predicate "subsystem == \"$APP_ID\" AND process == \"NookBar\"" 2>/dev/null | grep -cF "$1" || true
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

# macOS 27.2's MenuBarAgent once relaunched NookBar 16 ms after kill -9 of a copy with its zones collapsed, from the
# NookBar.app Launch Services prefers and with no argument, so on the real data folder (finding 22). For 1 s after a
# kill, a NookBar that started in the last 5 s without -NookBarDataFolder, this build or another, is quit before the
# next copy opens, so that the next copy neither hands over to it nor reads its icon as another app's item; the last
# step then says whether the real data folder changed.
quit_relaunched() {
  local pid i quit=0
  for ((i = 0; i < 10; i++)); do
    for pid in $(pgrep -x NookBar || true); do
      ps -p "$pid" -o args= | grep -qF -- "-NookBarDataFolder" && continue
      (($(ps -p "$pid" -o etime= | awk -F: '{ print ($1 * 60) + $2 }') < 5)) 2>/dev/null || continue
      echo "smoke: note: macOS relaunched NookBar after kill -9 as process $pid ($(ps -p "$pid" -o comm= | cut -c1-120)), with no data folder; quitting it" >&2
      kill -TERM "$pid" 2>/dev/null || true
      quit=1
    done
    sleep 0.1
  done
  ((quit)) || return 0
  for ((i = 0; i < 50; i++)); do
    [[ -z "$(pgrep -x NookBar | while read -r pid; do ps -p "$pid" -o args= | grep -qF -- "-NookBarDataFolder" || echo "$pid"; done)" ]] && return 0
    sleep 0.1
  done
  fail "a NookBar that macOS relaunched after kill -9 did not quit within 5 s of SIGTERM"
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

# The first line process $1 has logged since the smoke test began that contains $2, or nothing. sed reads to the end,
# so that `log show` never ends on a closed pipe.
log_first() {
  /usr/bin/log show --start "$START" --style compact \
    --predicate "subsystem == \"$APP_ID\" AND processID == $1" 2>/dev/null | grep -F "$2" | sed -n 1p || true
}

# Process $1's launch reading, as launch_reading_of picks it from the copy's log (see above): its launch scan, or the
# retry logged right after it. The unified log can lag behind the app, so while the pick may still change, as when a
# launch scan cut short has no scan after it yet, this looks again for up to 5 s, as `logged` does.
launch_reading() {
  local attempt reading=""
  for attempt in {1..10}; do
    reading="$(/usr/bin/log show --start "$START" --style compact \
      --predicate "subsystem == \"$APP_ID\" AND processID == $1" 2>/dev/null | launch_reading_of)" && break
    sleep 0.5
  done
  echo "$reading"
}

# The last scan line with trigger $2 of process $1, from its trigger on, or "none".
last_scan() {
  local line
  line="$(log_text "$1" "] Scan $2: ")"
  if [[ -n "$line" ]]; then echo "${line#*] Scan }"; else echo none; fi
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
  open -g -n "$BUNDLE" --args -NookBarDataFolder "$DATA" -NookBarOnboarding skip -NookBarDrags record "$@"
  for ((i = 0; i < 100; i++)); do
    pid="$(copies | grep -vxF -f <(tr ' ' '\n' <<<"$before" | grep .) || true)"
    [[ -n "$pid" ]] && break
    sleep 0.1
  done
  [[ -n "$pid" ]] || fail "no new copy started within 10 s"
  logged "$pid" "Added the status item" || fail "process $pid did not log that it added its status item"
  recorded_drags "$pid"
  echo "$pid"
}

# Fails unless process $1 logged that its drags are recorded, not posted (R7, INV4).
recorded_drags() {
  logged "$1" "Drags are recorded, not posted" || fail "process $1 did not log that its drags are recorded, not posted"
}

# The value at key path $2 of the JSON file $1, as plutil prints it (an array's count), or nothing.
json_value() {
  plutil -extract "$2" raw -o - "$1" 2>/dev/null || true
}

# Whatever happens, no copy this test opened keeps running, and its data folder goes.
cleanup() {
  local pid
  for pid in $(copies); do kill -TERM "$pid" 2>/dev/null || true; done
  rm -rf "$DATA_ROOT"
}
trap cleanup EXIT

START="$(date '+%Y-%m-%d %H:%M:%S')"

open -g -n "$BUNDLE" --args -NookBarDataFolder "$DATA" -NookBarDrags record "${CANARY_ARGS[@]}"
FIRST_STARTED=$SECONDS
sleep 5
[[ "$(count)" == 1 ]] || fail "expected one NookBar process after 5 s, found: $(copies | tr '\n' ' ')"
first="$(copies)"
[[ "$(app_type "$first")" == 'type="UIElement"' ]] || fail "process $first is not a UIElement: $(app_type "$first")"
logged "$first" "Added the status item" || fail "process $first did not log that it added its status item"
logged "$first" "answered" || fail "NookBarScanner did not answer process $first"
[[ "$(lock_pid)" == "$first" ]] || fail "session.lock does not name process $first: '$(lock_pid)'"
ok "one UIElement process ($first) added its status item, NookBarScanner answered, and session.lock names it"
recorded_drags "$first"
logged "$first" "Showed the welcome window at step 1 of 4" ||
  fail "process $first did not open the welcome window at step 1 on a first launch"
logged "$first" "Permission accessibility is" || fail "process $first did not log the state of Accessibility"
logged "$first" "Permission screen-recording is" || fail "process $first did not log the state of Screen Recording"
ok "on its first launch $first opened the welcome window at step 1 and logged its permission states"

logged "$first" "Scan launch:" || fail "process $first did not read the menu bar once launching ended"
scan_line="$(launch_reading "$first")"
if ! grep -qF "scanner trusted" <<<"$scan_line"; then
  grep -qF ": 0 items" <<<"$scan_line" || fail "an untrusted NookBarScanner read items: ${scan_line#*] Scan }"
  echo "smoke: NookBarScanner is not trusted, so smoke cannot check that no item of another app is left of NookBar's dividers before it collapses them; grant this Debug build Accessibility" >&2
  exit 2
fi
grep -qF ", complete;" <<<"$scan_line" ||
  fail "the launch reading of $first was not complete: ${scan_line#*] Scan }; latest retry: $(last_scan "$first" retry)"
grep -qF ", 6 NookBar's" <<<"$scan_line" ||
  fail "process $first did not find its icon, dividers, extensions and filler by their identifiers: ${scan_line#*] Scan }"
grep -qF "; zones: 0 always hidden, 0 hidden, " <<<"$scan_line" ||
  fail "an item is left of the Debug build's dividers, or the zones are unknown: ${scan_line#*] Scan }"
ok "process $first read the menu bar through NookBarScanner and found its icon, dividers, extensions and filler, with no other item left of them: ${scan_line#*] Scan }"

logged "$first" "Placed NookBar's 6 items: always-hidden-divider at " ||
  fail "process $first did not log where it placed its items"
placed="$(log_text "$first" "Placed NookBar's 6 items")"
grep -qE "always-hidden-divider at -?[0-9]+, always-hidden-extension at -?[0-9]+, hidden-divider at -?[0-9]+, hidden-filler at -?[0-9]+, hidden-extension at -?[0-9]+, icon at -?[0-9]+" <<<"$placed" ||
  fail "process $first placed its items in another order: ${placed#*] }"
xs="$(grep -oE ' at -?[0-9]+' <<<"$placed" | awk '{ print $2 }' | tr '\n' ' ')"
# Each pair may sit either way round; the always-hidden pair comes before the hidden pair, and both before the icon.
# The hidden pair's filler, the fourth x, is not judged: it sits between that pair's items on a Mac that never ran
# NookBar, and wherever macOS put it on one that knew five items, until a copy that posts its drags moves it there
# (R4, R5.c of SPEC-FURL-2026-11-24-004).
awk '{ if (!($1 < $3 && $1 < $5 && $2 < $3 && $2 < $5 && $3 < $6 && $5 < $6)) exit 1 }' <<<"$xs" ||
  fail "process $first's items are not left to right: $xs"
filler_place="$(awk '{ lo = $3 < $5 ? $3 : $5; hi = $3 < $5 ? $5 : $3
  print (lo < $4 && $4 < hi) ? "between the hidden pair" : "not between the hidden pair" }' <<<"$xs")"
logged "$first" "A menu is open at launch: false" || fail "process $first saw a menu open at launch, or did not check"
logged "$first" "Restored the zones as saved: hidden shown, always hidden shown" ||
  fail "process $first did not keep every zone shown on a first launch"
ok "process $first placed its six items, five left to right and the filler $filler_place ($xs), saw no menu open, and kept every zone shown"
first_scan="$scan_line"
frames="$(log_text "$first" "Accessibility frames of NookBar's items")"
[[ -n "$frames" ]] || fail "process $first did not log NookBar's items as Accessibility frames them"
ok "${frames#*] }"

# R3: with every zone shown and the bar the same for 25 s, the settle scan saves the layout as Everyday.
for ((i = 0; i < 60; i++)); do
  (($(pid_log_count "$first" "Created the layout:") > 0)) && break
  ((SECONDS - FIRST_STARTED > 60)) && break
  sleep 1
done
logged "$first" "Created the layout:" || fail "process $first did not save the layout within 60 s of its start"
[[ "$(stat -f %Lp "$DATA/profiles.json" 2>/dev/null)" == 600 ]] || fail "profiles.json is missing or not mode 0600"
[[ "$(json_value "$DATA/profiles.json" schemaVersion)" == 1 ]] || fail "profiles.json has no schemaVersion 1"
[[ "$(json_value "$DATA/profiles.json" profiles)" == 1 && "$(json_value "$DATA/profiles.json" profiles.0.name)" == Everyday ]] ||
  fail "profiles.json does not hold the one profile Everyday"
ok "process $first saved the layout: $(log_text "$first" "Created the layout:" | sed 's/.*Created the layout: //')"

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
open -g -n "$BUNDLE" --args -NookBarDataFolder "$DATA" -NookBarDrags record
sleep 5
[[ "$(copies)" == "$first" ]] || fail "after a second open, expected only $first, found: $(copies | tr '\n' ' ')"
logged "$first" "opened Settings" || fail "process $first did not log that it opened Settings"
logged "$first" "the welcome window stays open at step 1" ||
  fail "process $first did not keep its welcome window at step 1 when another copy asked for Settings"
logged "$first" "Open at login status:" || fail "process $first did not read the Open at login status for Settings"
[[ "$(copy_log_count "Showed the welcome window")" == 1 ]] ||
  fail "a copy other than $first opened a welcome window: $(copy_log_count "Showed the welcome window") in all"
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

open -g -n "$BUNDLE" --args -NookBarSecondCopy YES -NookBarDataFolder "$DATA" -NookBarOnboarding skip -NookBarDrags record
wait_for_count 2 50 || fail "a copy started with -NookBarSecondCopy YES did not run next to $first"
second="$(copies | grep -vx "$first")"
logged "$second" "Added the status item" || fail "process $second did not log that it added its status item"
recorded_drags "$second"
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
logged "$first" "Removed NookBar's 6 status items" || fail "process $first did not log that it removed its items"
[[ ! -e "$DATA/session.lock" ]] || fail "session.lock is still there after process $first quit"
ok "SIGTERM quit $first within 2 s, after it removed its six items and session.lock"

# The number of items of other apps in a launch scan's line: every item but NookBar's and the system items, which
# come and go as the microphone or a playing video uses them.
others_in() {
  local total system own
  total="$(grep -oE ': [0-9]+ items? from' <<<"$1" | grep -oE '[0-9]+')"
  system="$(grep -oE ', [0-9]+ system,' <<<"$1" | grep -oE '[0-9]+')"
  own="$(grep -oE ', [0-9]+ NookBar.s;' <<<"$1" | grep -oE '[0-9]+')"
  echo $((total - system - own))
}

crashed="$(start_copy -NookBarCollapseAfterLaunch YES)"
logged "$crashed" "Restored the zones as saved: hidden collapsed, always hidden collapsed" ||
  fail "process $crashed did not collapse its zones after launch"
logged "$crashed" "Collapsed: the hidden pair" ||
  fail "process $crashed did not check its collapse, so kill -9 would not meet collapsed zones"
kill -KILL "$crashed"
quit_relaunched
wait_for_count 0 20 || fail "process $crashed did not end after kill -9"
[[ -e "$DATA/session.lock" ]] || fail "kill -9 of process $crashed left no session.lock"
after="$(start_copy)"
logged "$after" "ended abnormally" || fail "process $after did not log that the previous session ended abnormally"
logged "$after" "Kept every zone shown: the previous session ended abnormally" ||
  fail "process $after did not keep every zone shown after an unclean session"
logged "$after" "Restored the zones as saved" && fail "process $after collapsed its zones after an unclean session"
logged "$after" "Scan launch:" || fail "process $after did not read the menu bar once launching ended"
after_scan="$(launch_reading "$after")"
grep -qF ", 6 NookBar's" <<<"$after_scan" ||
  fail "an item of process $crashed was left, or process $after's were not found: ${after_scan#*] Scan }"
[[ "$(others_in "$after_scan")" == "$(others_in "$first_scan")" ]] ||
  fail "process $after read $(others_in "$after_scan") items of other apps, the first copy $(others_in "$first_scan"): an item may be out of view: ${after_scan#*] Scan }"
ok "after kill -9 of $crashed with its zones collapsed, $after kept every zone shown and read its 6 items and the same $(others_in "$after_scan") items of other apps"
logged "$after" "Layout matches the saved one; recording resumes" ||
  fail "process $after did not find the bar as saved and clear the unsettled layout (R4.b)"
kill -HUP "$after"
wait_for_count 0 20 || fail "process $after did not quit within 2 s of SIGHUP"
logged "$after" "Received SIGHUP; quitting" || fail "process $after did not log SIGHUP"
logged "$after" "Removed NookBar's 6 status items" || fail "process $after did not remove its items on SIGHUP"
[[ ! -e "$DATA/session.lock" ]] || fail "session.lock is still there after SIGHUP quit process $after"
[[ "$(json_value "$DATA/settings.json" layoutUnsettled)" == false ]] ||
  fail "settings.json still marks the layout unsettled after process $after found the bar as saved"
ok "process $after found the bar as saved and cleared the unsettled layout"
clean="$(start_copy -NookBarCollapseAfterLaunch YES)"
logged "$clean" "ended abnormally" && fail "process $clean logged an unclean session after a normal quit"
logged "$clean" "Restored the zones as saved: hidden collapsed, always hidden collapsed" ||
  fail "process $clean did not collapse its zones after launch"
kill -INT "$clean"
wait_for_count 0 20 || fail "process $clean did not quit within 2 s of SIGINT"
logged "$clean" "Received SIGINT; quitting" || fail "process $clean did not log SIGINT"
logged "$clean" "Removed NookBar's 6 status items" || fail "process $clean did not remove its items on SIGINT"
[[ ! -e "$DATA/session.lock" ]] || fail "session.lock is still there after SIGINT quit process $clean"
ok "SIGHUP quit $after and SIGINT quit $clean within 2 s, each after removing its six items and session.lock"
# Slice 10 (HIDE-09, R3, R4.d): the record of the display that shows the icon, by its UUID, with the zones collapsed;
# zonesAtQuit then says every zone shown, so that only the record can collapse the next copy.
DISPLAY_UUID="$(json_value "$DATA/settings.json" menuBar.displays.0.display)"
[[ "$DISPLAY_UUID" =~ ^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$ ]] ||
  fail "process $clean did not write its display's record by a UUID: '$DISPLAY_UUID'"
[[ "$(json_value "$DATA/settings.json" menuBar.displays.0.zones.hidden)" == false &&
  "$(json_value "$DATA/settings.json" menuBar.displays.0.zones.alwaysHidden)" == false ]] ||
  fail "process $clean did not record every zone collapsed for its display"
python3 -I - "$DATA/settings.json" <<'PY'
import json, sys

path = sys.argv[1]
with open(path) as file:
    settings = json.load(file)
settings["menuBar"]["zonesAtQuit"] = {"hidden": True, "alwaysHidden": True}
# Step 11 checks the hidden pair's collapse, which Hidden held where it fits would skip (SPEC-FURL-2026-11-20-003).
settings["menuBar"]["showsHiddenWithRoom"] = False
with open(path, "w") as file:
    json.dump(settings, file)
PY
ok "process $clean wrote its display's record with every zone collapsed; zonesAtQuit now says every zone shown"
restorer="$(start_copy)"
logged "$restorer" "Restored the zones as saved: hidden collapsed, always hidden collapsed" ||
  fail "process $restorer did not collapse back as $clean left the zones"
logged "$restorer" "Kept every zone shown" && fail "process $restorer took a normal quit for an unclean session"
restorer_scan="$(launch_reading "$restorer")"
grep -qF ", 6 NookBar's" <<<"$restorer_scan" ||
  fail "an item of process $clean was left after it quit: ${restorer_scan#*] Scan }"
logged "$restorer" "Collapsed: the hidden pair" || fail "process $restorer did not check its collapse"
# The restore's own check is the copy's first collapse line: a later one may follow a move of its windows to another
# display, which sets no length with two displays (review of SPEC-FURL-2026-11-22-002).
collapsed="$(log_first "$restorer" "Collapsed: the hidden pair")"
changed="$(log_text "$restorer" "Zones: hidden collapsed, always hidden collapsed (restore)")"
even='collapsed length [0-9]+ pt on a ([0-9]+) pt main display'
spanning='collapsed lengths: divider [0-9]+ pt, extension [0-9]+ pt, for displays [0-9]+ to ([0-9]+) pt wide; windows on a ([0-9]+) pt display'
against_icon() {
  grep -qF "right item is against the icon at" <<<"$collapsed" && grep -qF "its left item is out of view" <<<"$collapsed"
}
if grep -qF "on a 2560 pt main display" <<<"$changed"; then
  grep -qF "right item is against the icon at 1080 pt; its left item is out of view" <<<"$collapsed" ||
    fail "on the 2560 pt main display the zones did not hide as S0 measured: ${collapsed#*] }"
elif [[ "$changed" =~ $spanning ]]; then
  # Two displays of different widths take the spanning pair wherever NookBar's windows are (SPEC-FURL-2026-11-22-002):
  # on the widest display its right item sits against the icon; a narrower display's bar may keep its divider at its
  # old place, set aside, with its other item out of view.
  if [[ "${BASH_REMATCH[1]}" == "${BASH_REMATCH[2]}" ]]; then
    against_icon || fail "on the widest display the spanning pair did not hide against the icon: ${collapsed#*] }"
  else
    against_icon || {
      grep -qF "is set aside on a display narrower than the widest; its other item (" <<<"$collapsed" &&
        grep -qF ") is out of view" <<<"$collapsed"
    } || fail "on a narrower display the spanning pair did not hide: ${collapsed#*] }"
  fi
elif [[ "$changed" =~ $even ]]; then
  # One display other than 2560 pt, or displays of one width: the even pair hides against the icon (review of
  # SPEC-FURL-2026-11-22-002).
  against_icon || fail "on a ${BASH_REMATCH[1]} pt main display the zones did not hide against the icon: ${collapsed#*] }"
else
  fail "process $restorer logged no collapsed length step 11 can judge: ${changed#*] }"
fi
ok "process $restorer collapsed back as saved: ${collapsed#*] }"
displays_line="$(log_text "$restorer" "Displays: ")"
remembered='([0-9]+) remembered'
[[ "$displays_line" =~ $remembered ]] && ((BASH_REMATCH[1] >= 1)) ||
  fail "process $restorer did not log the displays it knows, one of them remembered: ${displays_line#*] }"
ok "process $restorer collapsed back as its display's record says, not as zonesAtQuit: ${displays_line#*] }"
kill -TERM "$restorer"
wait_for_count 0 20 || fail "process $restorer did not quit within 2 s of SIGTERM"

# SPEC-FURL-2026-11-20-003 (R1.a, R7.a): with Show Hidden items on a display with room on again, the restore holds
# Hidden shown on a display with room and says why, or collapses it as saved on one without; the record stays collapsed.
python3 -I - "$DATA/settings.json" <<'PY'
import json, sys

path = sys.argv[1]
with open(path) as file:
    settings = json.load(file)
settings["menuBar"]["showsHiddenWithRoom"] = True
with open(path, "w") as file:
    json.dump(settings, file)
PY
roomer="$(start_copy)"
logged "$roomer" "Restored the zones as saved: hidden collapsed, always hidden collapsed" ||
  fail "process $roomer did not restore the zones as saved"
if logged "$roomer" "has room for Visible and Hidden"; then
  logged "$roomer" "Zones: hidden shown, always hidden collapsed (restore)" ||
    fail "process $roomer found room but did not hold Hidden shown: $(log_text "$roomer" "Room: ")"
  room="held Hidden shown: $(log_text "$roomer" "Room: " | sed 's/.*Room: //')"
else
  logged "$roomer" "Zones: hidden collapsed, always hidden collapsed (restore)" ||
    fail "process $roomer found no room but did not collapse as saved"
  room="collapsed Hidden as saved on a display without room"
fi
kill -TERM "$roomer"
wait_for_count 0 20 || fail "process $roomer did not quit within 2 s of SIGTERM"
[[ "$(json_value "$DATA/settings.json" menuBar.displays.0.zones.hidden)" == false ]] ||
  fail "process $roomer wrote its hold into its display's record"
ok "with Show Hidden items on a display with room, process $roomer $room"

# Slice 10 (HIDE-08, R2, R7): the notch switch on; a copy that records its drags never moves an item from the notch.
python3 -I - "$DATA/settings.json" <<'PY'
import json, sys

path = sys.argv[1]
with open(path) as file:
    settings = json.load(file)
settings["menuBar"]["moveFromNotch"] = True
with open(path, "w") as file:
    json.dump(settings, file)
PY
notcher="$(start_copy)"
logged "$notcher" "Scan launch:" || fail "process $notcher did not read the menu bar once launching ended"
notcher_displays="$(log_text "$notcher" "Displays: ")"
notched='([0-9]+) with a notch'
[[ "$notcher_displays" =~ $notched ]] || fail "process $notcher did not log its displays: ${notcher_displays#*] }"
if ((BASH_REMATCH[1] > 0)); then
  logged "$notcher" "Notch check: " || fail "process $notcher has a display with a notch but logged no notch check"
  under_line="$(log_text "$notcher" "visible items do not fit right of a notch")"
  under='Notch check: ([0-9]+) of'
  if [[ "$under_line" =~ $under ]] && ((BASH_REMATCH[1] > 0)); then
    # The copy logs a hold once a session, with the count of the check that met it first: after a launch scan that
    # NookBarScanner's deadline cut short, the retry may find more items than that line names (R4 of
    # SPEC-FURL-2026-11-21-003), so any count of the recording hold will do.
    held=""
    logged "$notcher" "items: recording" && held="$(log_text "$notcher" "items: recording")"
    held_pattern='Notch check: not moving ([0-9]+) items: recording'
    [[ "$held" =~ $held_pattern ]] && ((BASH_REMATCH[1] > 0)) ||
      fail "process $notcher found items under a notch and did not say that it records its drags: ${under_line#*] }"
  fi
  ok "with a display with a notch, process $notcher checked its reading: $(log_text "$notcher" "Notch check: " | sed 's/.*Notch check: //')"
else
  [[ "$(pid_log_count "$notcher" "Notch check: ")" == 0 ]] ||
    fail "process $notcher logged a notch check with no display with a notch"
  ok "with no display with a notch, process $notcher checked nothing"
fi
kill -TERM "$notcher"
wait_for_count 0 20 || fail "process $notcher did not quit within 2 s of SIGTERM"

# Started directly, so that its process ID is known; the restart helper opens the new copy the way Finder does.
"$EXECUTABLE" -NookBarRestartAfterLaunch YES -NookBarDataFolder "$DATA" -NookBarOnboarding skip -NookBarDrags record \
  >/dev/null 2>&1 &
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
recorded_drags "$restarting"
recorded_drags "$restarted"
[[ "$(lock_pid)" == "$restarted" ]] || fail "the restarted copy $restarted did not use the smoke test's data folder"
logged "$restarted" "Showed the welcome window at step 1 of 4" ||
  fail "the restarted copy $restarted did not open the welcome window again, as if quitting had finished it"
ok "Restart Now quit $restarting, and the new copy $restarted added its status item in the same data folder and opened the welcome window at step 1 again"
kill -TERM "$restarted"
wait_for_count 0 20 || fail "process $restarted did not quit within 2 s of SIGTERM"

# Slice 6 (R5, BAR-16): the user's own items come from layout.json in a data folder of their own, so that the steps
# above, which count NookBar's six items, are left as they were.
OWN_DATA="$DATA_ROOT/own"
mkdir -m 700 "$OWN_DATA"
cat >"$OWN_DATA/layout.json" <<'JSON'
{"schemaVersion": 1,
 "spacers": [{"id": "5A0E1B2C-0000-4000-8000-000000000001", "width": 16}],
 "groups": [{"id": "5A0E1B2C-0000-4000-8000-000000000002", "name": "Smoke", "members": []}],
 "widgets": [{"id": "5A0E1B2C-0000-4000-8000-000000000003", "symbol": "star", "badge": "", "action": "secondary-bar"}]}
JSON
chmod 600 "$OWN_DATA/layout.json"
layout_before="$(shasum "$OWN_DATA/layout.json")"
own="$(DATA="$OWN_DATA" start_copy)"
logged "$own" "Made NookBar's own items: 1 spacers, 1 groups, 1 widgets" ||
  fail "process $own did not make the spacer, the group's button and the widget of its layout.json"
logged "$own" "Scan launch:" || fail "process $own did not read the menu bar once launching ended"
own_scan="$(launch_reading "$own")"
if grep -qF ", 9 NookBar's" <<<"$own_scan"; then
  own_found="all 9 items as NookBar's own"
else
  # macOS puts new items at the left end, which a crowded menu bar leaves out of view (finding 23).
  own_found="$(grep -oE '[0-9]+ NookBar.s' <<<"$own_scan" || echo "an unknown number of") items as NookBar's own; the others had no room"
fi
kill -TERM "$own"
wait_for_count 0 20 || fail "process $own did not quit within 2 s of SIGTERM"
logged "$own" "Removed NookBar's 6 status items and 3 own items" ||
  fail "process $own did not log that it removed its six items and its three own items"
[[ "$(shasum "$OWN_DATA/layout.json")" == "$layout_before" ]] || fail "process $own rewrote layout.json"
ok "process $own made a spacer, a group's button and a widget from layout.json, its launch scan read $own_found, and SIGTERM removed all 9 items"

# Slice 7 (R1, R7, R9): the hotkey bench, in a data folder of its own, so that its shortcut for Hidden and the zones it
# moves touch no step above. Its events go to its own event target: no key leaves the process.
BENCH_DATA="$DATA_ROOT/bench"
mkdir -m 700 "$BENCH_DATA"
QUERY="query$RANDOM$RANDOM"
bench="$(DATA="$BENCH_DATA" start_copy -NookBarHotkeyBench 30 -NookBarLogCanary "$QUERY")"
finished=0
for ((i = 0; i < 60; i++)); do
  if (($(pid_log_count "$bench" "Hotkey bench finished") > 0)); then
    finished=1
    break
  fi
  sleep 1
done
((finished)) || fail "process $bench did not finish its hotkey bench within 60 s"
keyed="$(log_text "$bench" "Quick Search opened as the key window")"
grep -qF "Quick Search opened as the key window: true, NookBar frontmost: false" <<<"$keyed" ||
  fail "process $bench did not open Quick Search as the key window while another app stayed frontmost: ${keyed#*] }"
for action in quick-search toggle-hidden; do
  summary="$(log_text "$bench" "Shortcut latency (bench): $action ")"
  [[ -n "$summary" ]] || fail "process $bench logged no latency for $action: no data is not a pass"
  grep -qF "$action 30 presses" <<<"$summary" ||
    fail "process $bench did not time 30 presses of $action: ${summary#*] }"
  p95="$(grep -oE 'p95 [0-9.]+ ms' <<<"$summary" | cut -d ' ' -f 2)"
  awk -v p95="$p95" 'BEGIN { exit !(p95 != "" && p95 <= 40) }' ||
    fail "the p95 of $action is over 40 ms: ${summary#*] }"
  ok "process $bench timed ${summary#*(bench): }"
done
[[ "$(log_count "$QUERY")" == 0 ]] || fail "the query typed into Quick Search reached the log"
kill -TERM "$bench"
wait_for_count 0 20 || fail "process $bench did not quit within 2 s of SIGTERM"
logged "$bench" "Shortcut latency: quick-search 30 presses" ||
  fail "process $bench did not log Quick Search's latency as it quit"
ok "process $bench opened Quick Search as the key window while another app stayed frontmost, kept the query out of" \
  "the log, and logged each action's latency as it quit"

# Slice 8 (R2, R6, R8, R9): a profile's shortcut and Focus Mode's, from settings.json, pressed once each through the
# copy's own event target. The copy records its drags, so both are refused before anything moves or is written.
PROFILE_DATA="$DATA_ROOT/profiles"
mkdir -m 700 "$PROFILE_DATA"
PROFILE_NAME="profile$RANDOM$RANDOM"
EVERYDAY_ID="00000000-0000-4000-8000-000000000001"
WORK_ID="00000000-0000-4000-8000-000000000002"
cat >"$PROFILE_DATA/profiles.json" <<JSON
{"schemaVersion": 1, "activeProfile": "$EVERYDAY_ID", "profiles": [
 {"id": "$EVERYDAY_ID", "name": "Everyday", "symbol": "menubar.rectangle", "locked": false, "focusAllowlist": [],
  "arrangement": {"visible": [], "hidden": [], "alwaysHidden": []}, "unplaced": []},
 {"id": "$WORK_ID", "name": "$PROFILE_NAME", "symbol": "briefcase", "locked": true, "focusAllowlist": [],
  "arrangement": {"visible": [], "hidden": [], "alwaysHidden": []}, "unplaced": []}]}
JSON
# ⌃⌥⇧⌘F17 for Focus Mode and ⌃⌥⇧⌘F18 for the profile: keys nothing else on this Mac holds.
cat >"$PROFILE_DATA/settings.json" <<JSON
{"schemaVersion": 1,
 "shortcuts": {"focusMode": {"keyCode": 64, "modifiers": ["control", "option", "shift", "command"]},
               "profiles": [{"profile": "$WORK_ID", "keyCode": 79, "modifiers": ["control", "option", "shift", "command"]}]}}
JSON
chmod 600 "$PROFILE_DATA/profiles.json" "$PROFILE_DATA/settings.json"
profiles_before="$(shasum <"$PROFILE_DATA/profiles.json")"
profiled="$(DATA="$PROFILE_DATA" start_copy -NookBarHotkeyBench profiles)"
finished=0
for ((i = 0; i < 30; i++)); do
  if (($(pid_log_count "$profiled" "Profile bench finished") > 0)); then
    finished=1
    break
  fi
  sleep 1
done
((finished)) || fail "process $profiled did not finish its profile bench within 30 s"
logged "$profiled" "Profile bench finished: 2 presses" ||
  fail "process $profiled did not press both shortcuts: $(log_text "$profiled" "Profile bench")"
logged "$profiled" "Profile requested (shortcut): refused: no-accessibility" ||
  fail "process $profiled did not refuse the profile's shortcut, as a copy that records its drags must"
logged "$profiled" "Arranged (focus-mode): refused: no-accessibility" ||
  fail "process $profiled did not refuse Focus Mode's shortcut, as a copy that records its drags must"
[[ "$(log_count "$PROFILE_NAME")" == 0 ]] || fail "a profile's name reached the log"
[[ "$(shasum <"$PROFILE_DATA/profiles.json")" == "$profiles_before" ]] || fail "process $profiled rewrote profiles.json"
[[ -z "$(json_value "$PROFILE_DATA/settings.json" profiles.mode)" &&
  -z "$(json_value "$PROFILE_DATA/settings.json" profiles.focusFilterReturn)" ]] ||
  fail "process $profiled wrote a mode or a profile to return to into settings.json"
kill -TERM "$profiled"
wait_for_count 0 20 || fail "process $profiled did not quit within 2 s of SIGTERM"
ok "process $profiled registered a profile's shortcut and Focus Mode's from settings.json, refused both presses," \
  "kept the profile's name out of the log and left profiles.json as it was"

# Slice 9 (R4, R6, R7, R8, INV1, INV4): rules from rules.json. The shell rule has no approval, so NookBar reads no
# keychain item for it and runs nothing (Q14 of SPEC-FURL-2026-11-09-013); no test or script runs a rule's command.
# RULE-14 (R1.c, R6, INV4 of SPEC-FURL-2026-11-10-006): the AppleScript rule has no approval either, so no osascript
# runs and Automation is neither read nor asked; no script runs real AppleScript.
RULES_DATA="$DATA_ROOT/rules"
mkdir -m 700 "$RULES_DATA"
RULE_NAME="rule$RANDOM$RANDOM"
NETWORK="net$RANDOM$RANDOM"
TOUCHED="$DATA_ROOT/shell-rule-ran"
SCRIPT_APP="com.example.app$RANDOM$RANDOM"
SCRIPT_TEXT="script$RANDOM$RANDOM"
now_minute=$((10#$(date +%H) * 60 + 10#$(date +%M)))
cat >"$RULES_DATA/rules.json" <<JSON
{"schemaVersion": 1, "rules": [
 {"id": "00000000-0000-4000-8000-000000000011", "name": "$RULE_NAME window", "isEnabled": true,
  "trigger": {"kind": "timeWindow", "startMinute": $(((now_minute + 1439) % 1440)), "endMinute": $(((now_minute + 10) % 1440)),
              "weekdays": []},
  "action": {"kind": "showZone", "zone": "hidden", "seconds": null}},
 {"id": "00000000-0000-4000-8000-000000000012", "name": "$RULE_NAME shell", "isEnabled": true,
  "trigger": {"kind": "shellCommand", "command": "touch $TOUCHED", "intervalSeconds": 60, "approval": null},
  "action": {"kind": "showZone", "zone": "always-hidden", "seconds": 5}},
 {"id": "00000000-0000-4000-8000-000000000013", "name": "$RULE_NAME wifi", "isEnabled": true,
  "trigger": {"kind": "wifiJoined", "networkName": "$NETWORK"},
  "action": {"kind": "showZone", "zone": "hidden", "seconds": 10}},
 {"id": "00000000-0000-4000-8000-000000000014", "name": "$RULE_NAME applescript", "isEnabled": true,
  "trigger": {"kind": "appleScript", "target": "$SCRIPT_APP", "script": "return \"$SCRIPT_TEXT\"", "intervalSeconds": 60,
              "approval": null},
  "action": {"kind": "showZone", "zone": "hidden", "seconds": 5}}]}
JSON
chmod 600 "$RULES_DATA/rules.json"
ruled="$(DATA="$RULES_DATA" start_copy)"
for line in "Rule sources: applescript, clock, shell" "Rule fired (time-window): showed hidden until its window ends" \
  "Rule skipped (shell): not-approved" "Rule skipped (wifi): needs-location" "Permission location is " \
  "Rule skipped (applescript): not-approved"; do
  logged "$ruled" "$line" || fail "process $ruled did not log \"$line\": $(log_text "$ruled" "Rule ")"
done
[[ "$(pid_log_count "$ruled" "Rule check:")" == 0 ]] || fail "process $ruled checked a shell rule that is not approved"
[[ "$(pid_log_count "$ruled" "AppleScript check:")" == 0 ]] ||
  fail "process $ruled checked an AppleScript rule that is not approved"
for ((i = 0; i < 20; i++)); do
  [[ -f "$RULES_DATA/rule-log.json" ]] && break
  sleep 0.5
done
[[ -f "$RULES_DATA/rule-log.json" ]] || fail "process $ruled wrote no rule-log.json within 10 s of its first outcome"
[[ "$(stat -f %Lp "$RULES_DATA/rule-log.json")" == 600 ]] || fail "rule-log.json is not 0600"
[[ "$(json_value "$RULES_DATA/rule-log.json" schemaVersion)" == 1 ]] || fail "rule-log.json has no schemaVersion 1"
[[ "$(json_value "$RULES_DATA/rule-log.json" entries)" == 4 ]] ||
  fail "rule-log.json holds $(json_value "$RULES_DATA/rule-log.json" entries) entries, not the four outcomes"
! grep -qF -e "$RULE_NAME" -e "$NETWORK" -e "touch" -e "$SCRIPT_APP" -e "$SCRIPT_TEXT" "$RULES_DATA/rule-log.json" ||
  fail "rule-log.json holds a rule's name, a network, a command, an app or a script"
[[ ! -e "$TOUCHED" ]] || fail "process $ruled ran the command of a shell rule that is not approved"
kill -TERM "$ruled"
wait_for_count 0 20 || fail "process $ruled did not quit within 2 s of SIGTERM"
logged "$ruled" "Rule lease ended (hidden): quit" || fail "process $ruled did not end its rule's hold as it quit"
[[ "$(log_count "$RULE_NAME")" == 0 && "$(log_count "$NETWORK")" == 0 && "$(log_count "$TOUCHED")" == 0 &&
  "$(log_count "$SCRIPT_APP")" == 0 && "$(log_count "$SCRIPT_TEXT")" == 0 ]] ||
  fail "a rule's name, network, command, app or script reached the log"
[[ ! -e "$TOUCHED" ]] || fail "process $ruled ran the command of a shell rule that is not approved"
ok "process $ruled fired a time window that holds now and held Hidden until it quit, ran no command or AppleScript" \
  "it has no approval for, waited for Location without asking, and kept names, networks, commands, apps and scripts" \
  "out of the log and rule-log.json (0600)"

# Slice 11 (R1, R2, R7, R9, INV1): the style's overlays, in a data folder of their own. A display whose menu bar is not
# on screen, as under a full-screen app, gets its overlay hidden, so the counts compare overlays with displays shown.
STYLE_DATA="$DATA_ROOT/style"
mkdir -m 700 "$STYLE_DATA"
cat >"$STYLE_DATA/settings.json" <<'JSON'
{"schemaVersion": 1, "welcome": {"done": true, "step": "settings"},
 "appearance": {"style": {"fill": {"kind": "solid", "color": {"red": 0.1, "green": 0.1, "blue": 0.12, "alpha": 0.6}},
                          "cornerRadius": 8, "borderWidth": 1,
                          "borderColor": {"red": 1, "green": 1, "blue": 1, "alpha": 0.25}, "shadow": true},
                "perDisplay": false, "displays": []}}
JSON
chmod 600 "$STYLE_DATA/settings.json"
styled="$(DATA="$STYLE_DATA" start_copy)"
logged "$styled" "Style: on, " || fail "process $styled did not log its style at launch: $(log_text "$styled" "Style")"
style_line="$(log_text "$styled" "Style overlays: ")"
overlays='Style overlays: ([0-9]+) of ([0-9]+) displays \(launch\)'
[[ "$style_line" =~ $overlays ]] || fail "process $styled logged no overlays at launch: ${style_line#*] }"
made="${BASH_REMATCH[1]}"
shown_displays="${BASH_REMATCH[2]}"
((made > 0)) || fail "process $styled made no overlay for its style"
order_line="$(log_text "$styled" "Style overlay order: ")"
behind='behind the menu bar on ([0-9]+) of ([0-9]+) displays'
[[ "$order_line" =~ $behind ]] || fail "process $styled did not check its overlays' order: ${order_line#*] }"
[[ "${BASH_REMATCH[1]}" == "${BASH_REMATCH[2]}" ]] ||
  fail "an overlay of process $styled was not behind its menu bar: ${order_line#*] }"
[[ "$(pid_log_count "$styled" "covered the menu bar")" == 0 ]] ||
  fail "an overlay of process $styled stood in front of a menu bar"
kill -TERM "$styled"
wait_for_count 0 20 || fail "process $styled did not quit within 2 s of SIGTERM"
logged "$styled" "Style overlays closed: $made" || fail "process $styled did not close its $made overlays as it quit"
crashed="$(DATA="$STYLE_DATA" start_copy)"
logged "$crashed" "Style: on, " || fail "process $crashed did not log its style at launch"
kill -9 "$crashed"
wait_for_count 0 20 || fail "process $crashed did not end within 2 s of kill -9"
quit_relaunched
plain="$(DATA="$OWN_DATA" start_copy)"
logged "$plain" "Style: off, 0 overlays, 0 NookBar windows at the menu level" ||
  fail "process $plain found a window of a NookBar at the menu level after kill -9: $(log_text "$plain" "Style:")"
kill -TERM "$plain"
wait_for_count 0 20 || fail "process $plain did not quit within 2 s of SIGTERM"
ok "process $styled put $made overlays behind the menu bars of $shown_displays displays and closed them as it quit;" \
  "after kill -9 of process $crashed the next copy found no window of a NookBar at the menu level"

warnings="$(/usr/bin/log show --start "$START" --style compact \
  --predicate 'process == "NookBar" AND eventMessage CONTAINS "attempt to set length"' 2>/dev/null |
  grep -cF "attempt to set length" || true)"
[[ "$warnings" == 0 ]] || fail "AppKit logged \"attempt to set length\" $warnings times"
ok "AppKit never logged a status item length past its maximum"

# The counts below take the lines of processes named NookBar alone, so they read nothing unless the log names the
# copies so: every copy logged that it added its status item.
(($(copy_log_count "Added the status item") > 0)) ||
  fail "the log names no process NookBar that added its status item, so the counts below would read nothing"
ok "the log names the copies NookBar, so the counts below read their lines"
[[ "$(copy_log_count "Posted a drag")" == 0 ]] || fail "a copy posted a drag: $(copy_log_count "Posted a drag") in all"
ok "no copy posted a drag"
[[ "$(copy_log_count "Posted a delegated")" == 0 ]] ||
  fail "a copy posted a delegated click: $(copy_log_count "Posted a delegated") in all"
ok "no copy posted a delegated click"

[[ "$(copy_log_count "Asked macOS for")" == 0 ]] ||
  fail "a copy asked macOS for a permission without a press of Allow…"
[[ "$(copy_log_count "Registered NookBar as a login item")" == 0 &&
  "$(copy_log_count "register NookBar as a login item")" == 0 ]] ||
  fail "a copy registered NookBar as a login item, or tried to, without the user's action"
ok "no copy asked macOS for a permission or registered NookBar as a login item"
[[ "$(log_count "$DISPLAY_UUID")" == 0 ]] || fail "a line of NookBar's log holds the UUID of the display it remembers"
ok "no line of NookBar's log holds a display's UUID"

written="$(ls -A "$DATA" | grep -vxE 'settings\.json|session\.lock|profiles\.json' | tr '\n' ' ' || true)"
[[ -z "${written// /}" ]] || fail "a copy wrote a data file besides settings.json, session.lock and profiles.json: $written"
ok "no copy wrote a data file besides settings.json, session.lock and profiles.json"

[[ "$(real_listing)" == "$REAL_BEFORE" ]] || fail "the real data folder changed during the smoke test"
[[ "$(defaults_hash)" == "$DEFAULTS_BEFORE" ]] || fail "NookBar's real defaults changed during the smoke test"
[[ "$(spacing_hash)" == "$SPACING_BEFORE" ]] || fail "the system spacing keys changed during the smoke test"
ok "the real data folder, NookBar's defaults and the system spacing keys are as they were"
echo "smoke: PASS"
