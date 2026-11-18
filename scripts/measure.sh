#!/usr/bin/env bash
# make measure (PERF-09): builds the measure build, the Release configuration for this Mac's chip compiled with
# NOOKBAR_MEASURE so that -NookBarDataFolder and -NookBarOnboarding work (the shipped Release build has neither,
# ADR-FURL-2026-11-06-002), runs it with a data folder under build/measure and the welcome window skipped, so that no
# window opens, and compares with the budgets in
# scripts/measure-budgets.txt (MEASURE_BUDGETS names another file):
#   - footprint after 60 s at idle with no window open, counted from 10 s after the status item appears (PERF-01);
#   - average CPU and idle wakeups per second over those 60 s (PERF-02);
#   - network sockets (DIAG-05) and data files written (DATA-02) during those 60 s, both 0;
#   - menu bar scans during those 60 s, 0 (SCAN-08): the measure build is ad hoc whatever identity
#     Config/Local.xcconfig names, so it has no Accessibility grant, its launch scan says NookBarScanner is not trusted
#     and no settle scan follows; it stops with exit 2 when the build is not ad hoc, when the launch scan says
#     trusted, or when another app opened or quit during the idle run, and the launch scan must find the main
#     display's menu bar on screen without Screen Recording (HIDE-19);
#   - the median of 10 warm launches, from process start to the status item, after one launch that is not counted
#     (PERF-04).
# Then, for the menu bar's style (STYLE-07, R6 of SPEC-FURL-2026-11-10-002), a second idle run with a style on every
# display (a material, a radius, a border and the shadow) in a data folder of its own: CPU and wakeups against the same
# budgets, no look drawn after launch, and its footprint less the first run's against style_footprint_delta_mb; and a
# run with -NookBarStyleBench (STYLE_BENCH=slow blocks 25 ms a frame, to see it fail) that fades each overlay for 1 s:
# the 95th percentile of its display link's intervals against style_frame_factor times the nominal one, with at least
# half the nominal frames.
# The data folder holds rules.json with an app rule, a battery rule and a time window that does not hold
# now, so that the idle run counts the cost of the sources they start: notifications and one timer, no poll (RULE-01,
# R9 of SPEC-FURL-2026-11-09-013). The app rule names an app that never runs, so that no rule fires and nothing is
# written.
# It also keeps the launch signposts. Results go to build/measure/: summary.txt (each budget with its value and pass or
# fail) and the raw files beside it. It first takes the run lock (scripts/run-lock.sh) for its whole run, its build
# included, and stops with exit 2, naming the holder, while smoke, snapshots, measure or probes runs from any checkout.
# It opens and builds nothing while another NookBar of any build runs, a process named NookBar (pgrep -x matches the
# last part of argv[0]; a build, codesign or a shell that only names NookBar's path does not count), exits 2 when a
# precondition is missing or the build fails and 1 when a budget fails or a reading is missing, and checks that the
# real data folder and NookBar's real defaults, which the build reads under NookBar's bundle ID, look as before. CI
# never runs it.
#   make measure
set -euo pipefail
cd -P "$(dirname "$0")/.."

APP_ID="com.lucasvu-labs.nookbar"
OUT="$PWD/build/measure"
DERIVED="$OUT/DerivedData"
APP="$DERIVED/Build/Products/Release/NookBar.app"
EXECUTABLE="$APP/Contents/MacOS/NookBar"
DATA="$OUT/data"
STYLE_DATA="$OUT/style-data"
STYLE_BENCH="${STYLE_BENCH:-run}"
REAL_DATA="$HOME/Library/Application Support/$APP_ID"
BUDGETS="${MEASURE_BUDGETS:-scripts/measure-budgets.txt}"
ARCH="$(uname -m)"
IDLE_SECONDS=60
# Launching ends with work that runs once, such as NookBarScanner's handshake: the idle run starts after it.
SETTLE_SECONDS=10

stop() {
  echo "measure: $*" >&2
  exit 2
}

# A reading that could not be taken fails the run, as a budget does.
missing() {
  echo "measure: FAIL: $*" >&2
  exit 1
}

NUMBER='^[0-9]+([.][0-9]+)?$'

# shellcheck source=scripts/run-lock.sh
source scripts/run-lock.sh
take_run_lock measure
others="$(pgrep -x NookBar | tr '\n' ' ' || true)"
[[ -z "$others" ]] || stop "NookBar already runs (pid ${others% }); quit it first (make kill quits the Debug build)"
[[ -r "$BUDGETS" ]] || stop "no budgets file at $BUDGETS"
budget() { awk -v key="$1" '$1 == key { print $2 }' "$BUDGETS"; }
for key in footprint_mb cpu_percent idle_wakeups_per_second launch_ms style_footprint_delta_mb style_frame_factor; do
  [[ -n "$(budget "$key")" ]] || stop "$BUDGETS has no $key"
done

real_listing() { ls -laT "$REAL_DATA" 2>/dev/null || echo absent; }
REAL_BEFORE="$(real_listing)"
# A hash of NookBar's real defaults, as scripts/snapshots.sh takes it.
defaults_hash() { { defaults export "$APP_ID" - 2>/dev/null || true; } | shasum | cut -d ' ' -f 1; }
DEFAULTS_BEFORE="$(defaults_hash)"

mkdir -p "$OUT"
rm -rf "$DATA" "$STYLE_DATA" "$OUT"/*.txt
mkdir -m 700 "$DATA" "$STYLE_DATA"
cat >"$STYLE_DATA/settings.json" <<'JSON'
{"schemaVersion": 1, "welcome": {"done": true, "step": "settings"},
 "appearance": {"style": {"fill": {"kind": "material", "material": "menu"}, "cornerRadius": 12, "borderWidth": 2,
                          "borderColor": {"red": 1, "green": 1, "blue": 1, "alpha": 0.25}, "shadow": true},
                "perDisplay": false, "displays": []}}
JSON
chmod 600 "$STYLE_DATA/settings.json"
window_start=$(((10#$(date +%H) * 60 + 10#$(date +%M) + 360) % 1440))
cat >"$DATA/rules.json" <<JSON
{"schemaVersion": 1, "rules": [
 {"id": "00000000-0000-4000-8000-000000000021", "name": "App", "isEnabled": true,
  "trigger": {"kind": "appActivated", "bundleIdentifier": "com.lucasvu-labs.nookbar.measure-never-runs"},
  "action": {"kind": "showZone", "zone": "hidden", "seconds": 10}},
 {"id": "00000000-0000-4000-8000-000000000022", "name": "Battery", "isEnabled": true,
  "trigger": {"kind": "batteryBelow", "percent": 5}, "action": {"kind": "showZone", "zone": "hidden", "seconds": 10}},
 {"id": "00000000-0000-4000-8000-000000000023", "name": "Window", "isEnabled": true,
  "trigger": {"kind": "timeWindow", "startMinute": $window_start, "endMinute": $(((window_start + 1) % 1440)), "weekdays": []},
  "action": {"kind": "showZone", "zone": "hidden", "seconds": null}}]}
JSON
chmod 600 "$DATA/rules.json"
echo "measure: building the measure build for $ARCH"
# 9>&-: the build does not inherit the run lock, so that a daemon of Xcode's that outlives it does not keep it.
# CODE_SIGN_IDENTITY=- and DEVELOPMENT_TEAM= keep the measure build ad hoc whatever Config/Local.xcconfig names.
xcodebuild -project NookBar.xcodeproj -scheme NookBar -derivedDataPath "$DERIVED" -configuration Release \
  -destination "platform=macOS,arch=$ARCH" ARCHS="$ARCH" ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) NOOKBAR_MEASURE' build >"$OUT/build.log" 2>&1 9>&- \
  || stop "the measure build failed; see $OUT/build.log"
# An ad hoc signature changes with every build, so macOS gives the measure build no Accessibility grant. Signed with
# the identity Config/Local.xcconfig names, as other Release builds are, it would share the Debug build's grant, and
# its scans would fall into the idle run (ADR-FURL-2026-11-13-002).
signature="$(codesign --display --verbose=2 "$APP" 2>&1)" || stop "codesign cannot read the measure build"
grep -q '^Signature=adhoc' <<<"$signature" ||
  stop "the measure build is not ad hoc, so it could share the Debug build's Accessibility grant"
# Without the hook the build would use the real data folder: stop before it runs.
grep -qa NookBarDataFolder "$EXECUTABLE" || stop "the measure build does not take -NookBarDataFolder; NOOKBAR_MEASURE did not reach it"
# Without it the welcome window would open in every launch of the empty data folder.
grep -qa NookBarOnboarding "$EXECUTABLE" || stop "the measure build does not take -NookBarOnboarding; NOOKBAR_MEASURE did not reach it"
# Without it a measure run could post a drag; it records them instead (slice 5, INV4). An optimized build keeps a
# string of 15 bytes or fewer, as NookBarDrags, inside its code, so the recorder's message stands in for the name.
grep -qa "Drags are recorded, not posted" "$EXECUTABLE" ||
  stop "the measure build has no drag recorder, so it would not take -NookBarDrags; NOOKBAR_MEASURE did not reach it"

copies() { pgrep -f "^${EXECUTABLE}( |\$)" || true; }

# Process $1's log lines containing $2 since the run began, looking for up to 10 s.
log_line() {
  local attempt line
  for attempt in {1..20}; do
    line="$(/usr/bin/log show --start "$START" --style compact \
      --predicate "subsystem == \"$APP_ID\" AND processID == $1" 2>/dev/null | grep -F "$2" | tail -n 1 || true)"
    [[ -n "$line" ]] && { echo "$line"; return 0; }
    sleep 0.5
  done
  return 1
}

# Opens the measure build on data folder $1 (the first run's by default), with any further arguments, and prints its
# pid once it runs.
launch() {
  local pid i folder="${1:-$DATA}"
  (($# > 0)) && shift
  open -g -n "$APP" --args -NookBarDataFolder "$folder" -NookBarOnboarding skip -NookBarDrags record "$@"
  for ((i = 0; i < 100; i++)); do
    pid="$(copies | head -n 1)"
    [[ -n "$pid" ]] && { echo "$pid"; return 0; }
    sleep 0.1
  done
  return 1
}

quit() {
  local i
  kill -TERM "$1" 2>/dev/null || true
  for ((i = 0; i < 50; i++)); do
    kill -0 "$1" 2>/dev/null || return 0
    sleep 0.1
  done
  kill -KILL "$1" 2>/dev/null || true
}

cleanup() {
  local pid
  for pid in $(copies); do quit "$pid"; done
}
trap cleanup EXIT

# CPU time as `ps -o cputime` prints it ([[dd-]hh:]mm:ss.cc), in seconds.
cpu_seconds() {
  ps -o cputime= -p "$1" | awk '{
    n = split($1, part, ":"); seconds = 0
    for (i = 1; i <= n; i++) { value = part[i]; sub(/^[0-9]+-/, "", value); seconds = seconds * 60 + value }
    if ($1 ~ /^[0-9]+-/) { split($1, day, "-"); seconds += day[1] * 86400 }
    print seconds
  }'
}
idle_wakeups() { top -l 1 -pid "$1" -stats pid,idlew | awk -v pid="$1" '$1 == pid { print $2 }'; }
# How much a counter read $1 and then $2 rose per second over $3 seconds, times $4, in printf format $5; nothing when
# either reading is missing.
rate() {
  [[ "$1" =~ $NUMBER && "$2" =~ $NUMBER ]] || return 0
  awk -v a="$1" -v b="$2" -v s="$3" -v k="$4" -v f="$5" 'BEGIN { printf f, (b - a) / s * k }'
}
# lsof exits 1 when the process has no network file, which is the case NookBar wants.
network_sockets() { { lsof -nP -a -p "$1" -i 2>/dev/null || true; } | awk 'NR > 1' | wc -l | tr -d ' '; }

START="$(date '+%Y-%m-%d %H:%M:%S')"

echo "measure: idle run, $IDLE_SECONDS s"
pid="$(launch)" || missing "the measure build did not start"
log_line "$pid" "Added the status item" >/dev/null || missing "process $pid did not add its status item"
log_line "$pid" "Drags are recorded, not posted" >/dev/null || stop "process $pid does not record drags, so it could post them"
sleep "$SETTLE_SECONDS"
scan_line="$(log_line "$pid" "Scan launch:")" || missing "process $pid did not read the menu bar after launching"
grep -qF "scanner not trusted" <<<"$scan_line" ||
  stop "the measure build is trusted for Accessibility, so a settle scan would fall into the idle run: ${scan_line#*Scan launch: }"
grep -qF "main menu bar on screen" <<<"$scan_line" ||
  missing "the launch scan found the main display's menu bar off screen; is a full-screen app showing there? ${scan_line#*Scan launch: }"
IDLE_START="$(date '+%Y-%m-%d %H:%M:%S')"
data_before="$(cd "$DATA" && ls -laT)"
cpu_start="$(cpu_seconds "$pid")"
wakeups_start="$(idle_wakeups "$pid")"
sockets=0
for step in 1 2 3; do
  sockets=$((sockets + $(network_sockets "$pid")))
  sleep $((IDLE_SECONDS / 3))
done
sockets=$((sockets + $(network_sockets "$pid")))
IDLE_END="$(date '+%Y-%m-%d %H:%M:%S')"
cpu_end="$(cpu_seconds "$pid")"
wakeups_end="$(idle_wakeups "$pid")"
data_after="$(cd "$DATA" && ls -laT)"
footprint -p "$pid" >"$OUT/footprint.txt" 2>&1 || true
footprint_mb="$(awk '/phys_footprint:/ { value = $2; unit = $3
  if (unit == "KB") value /= 1024; if (unit == "GB") value *= 1024; printf "%.1f", value; exit }' "$OUT/footprint.txt")"
quit "$pid"
cpu_percent="$(rate "$cpu_start" "$cpu_end" "$IDLE_SECONDS" 100 %.3f)"
wakeups="$(rate "$wakeups_start" "$wakeups_end" "$IDLE_SECONDS" 1 %.2f)"
written=0
[[ "$data_before" == "$data_after" ]] || written=1
# The scans logged in the idle run, one trigger per line.
/usr/bin/log show --start "$IDLE_START" --end "$IDLE_END" --style compact \
  --predicate "subsystem == \"$APP_ID\" AND processID == $pid" 2>/dev/null |
  sed -n 's/.*\] Scan \([a-z-]*\):.*/\1/p' >"$OUT/idle-scans.txt" || true
idle_scans="$(grep -c . "$OUT/idle-scans.txt" || true)"
if grep -qxE 'apps-launched|apps-quit' "$OUT/idle-scans.txt"; then
  stop "another app opened or quit during the idle run, and NookBar scanned for it ($(tr '\n' ' ' <"$OUT/idle-scans.txt")); run make measure again"
fi
printf '%s\n--- after %s s\n%s\n' "$data_before" "$IDLE_SECONDS" "$data_after" >"$OUT/data-folder.txt"

echo "measure: idle run with a style on every display, $IDLE_SECONDS s"
pid="$(launch "$STYLE_DATA")" || missing "the styled measure build did not start"
log_line "$pid" "Added the status item" >/dev/null || missing "process $pid did not add its status item"
style_line="$(log_line "$pid" "Style: on, ")" || missing "process $pid did not put its style on"
sleep "$SETTLE_SECONDS"
style_cpu_start="$(cpu_seconds "$pid")"
style_wakeups_start="$(idle_wakeups "$pid")"
sleep "$IDLE_SECONDS"
style_cpu_end="$(cpu_seconds "$pid")"
style_wakeups_end="$(idle_wakeups "$pid")"
footprint -p "$pid" >"$OUT/style-footprint.txt" 2>&1 || true
style_footprint_mb="$(awk '/phys_footprint:/ { value = $2; unit = $3
  if (unit == "KB") value /= 1024; if (unit == "GB") value *= 1024; printf "%.1f", value; exit }' "$OUT/style-footprint.txt")"
quit "$pid"
closed_line="$(log_line "$pid" "Style overlays closed: ")" || missing "process $pid did not close its overlays as it quit"
style_redraws="$(sed -n 's/.*looks applied after launch: \([0-9][0-9]*\).*/\1/p' <<<"$closed_line")"
style_cpu="$(rate "$style_cpu_start" "$style_cpu_end" "$IDLE_SECONDS" 100 %.3f)"
style_wakeups="$(rate "$style_wakeups_start" "$style_wakeups_end" "$IDLE_SECONDS" 1 %.2f)"
style_delta=""
[[ "$footprint_mb" =~ $NUMBER && "$style_footprint_mb" =~ $NUMBER ]] &&
  style_delta="$(awk -v a="$footprint_mb" -v b="$style_footprint_mb" 'BEGIN { d = b - a; if (d < 0) d = 0; printf "%.1f", d }')"
echo "${style_line#*] }" >"$OUT/style.txt"

echo "measure: the style's fade on each display ($STYLE_BENCH)"
pid="$(launch "$STYLE_DATA" -NookBarStyleBench "$STYLE_BENCH")" || missing "the bench's measure build did not start"
for ((i = 0; i < 6; i++)); do
  log_line "$pid" "Style bench finished" >/dev/null && break
done
log_line "$pid" "Style bench finished" >/dev/null || missing "process $pid did not finish the style's bench"
/usr/bin/log show --start "$START" --style compact \
  --predicate "subsystem == \"$APP_ID\" AND processID == $pid" 2>/dev/null |
  sed -n 's/.*\(Style bench: display .*\)$/\1/p' >"$OUT/style-bench.txt" || true
quit "$pid"
[[ -s "$OUT/style-bench.txt" ]] || missing "the style's bench measured no display"

echo "measure: 1 + 10 launches"
launches=()
for i in $(seq 0 10); do
  pid="$(launch)" || missing "launch $i did not start"
  line="$(log_line "$pid" "Added the status item")" || missing "launch $i did not add its status item"
  quit "$pid"
  ms="$(sed -n 's/.*Added the status item \([0-9][0-9]*\) ms after the process started.*/\1/p' <<<"$line")"
  [[ -n "$ms" ]] || missing "launch $i logged no launch time: $line"
  ((i > 0)) && launches+=("$ms")
done
printf '%s\n' "${launches[@]}" >"$OUT/launches.txt"
launch_ms="$(sort -n "$OUT/launches.txt" | awk '{ value[NR] = $1 } END { print int((value[5] + value[6]) / 2) }')"

/usr/bin/log show --signpost --start "$START" --style compact \
  --predicate "subsystem == \"$APP_ID\"" >"$OUT/signposts.txt" 2>/dev/null || true
# The Launch interval (from NookBarRuntime's start to its status item) of each process, in ms.
awk '/\] Launch$/ && /begin\]/ { split($2, t, ":"); begin[$4] = t[1] * 3600 + t[2] * 60 + t[3] }
  /\] Launch$/ && /end\]/ && ($4 in begin) { split($2, t, ":"); print int((t[1] * 3600 + t[2] * 60 + t[3] - begin[$4]) * 1000) }' \
  "$OUT/signposts.txt" | sort -n >"$OUT/launch-intervals.txt"
intervals="$(grep -c . "$OUT/launch-intervals.txt" || true)"
interval_ms="$(awk '{ value[NR] = $1 } END { if (NR) print value[int((NR + 1) / 2)] }' "$OUT/launch-intervals.txt")"

failed=0
report() { # name, value, unit, budget; a value that is not a number is a reading that is missing
  local name="$1" value="$2" unit="$3" limit="$4" verdict=pass
  if [[ ! "$value" =~ $NUMBER ]]; then
    value=missing verdict=fail failed=1
  elif ! awk -v v="$value" -v l="$limit" 'BEGIN { exit !(v <= l) }'; then
    verdict=fail failed=1
  fi
  printf '%-15s %10s %-8s budget %8s %-8s %s\n' "$name" "$value" "$unit" "$limit" "$unit" "$verdict"
}
report_least() { # name, value, unit, least; a value that is not a number is a reading that is missing
  local name="$1" value="$2" unit="$3" least="$4" verdict=pass
  if [[ ! "$value" =~ $NUMBER ]]; then
    value=missing verdict=fail failed=1
  elif ! awk -v v="$value" -v l="$least" 'BEGIN { exit !(v >= l) }'; then
    verdict=fail failed=1
  fi
  printf '%-15s %10s %-8s least  %8s %-8s %s\n' "$name" "$value" "$unit" "$least" "$unit" "$verdict"
}
{
  echo "NookBar make measure, $(date '+%Y-%m-%d %H:%M'), macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion)), $ARCH"
  report footprint "$footprint_mb" MB "$(budget footprint_mb)"
  report cpu "$cpu_percent" % "$(budget cpu_percent)"
  report "idle wakeups" "$wakeups" "/s" "$(budget idle_wakeups_per_second)"
  report "launch median" "$launch_ms" ms "$(budget launch_ms)"
  report "network" "$sockets" sockets 0
  report "data writes" "$written" files 0
  report "idle scans" "$idle_scans" scans 0
  report "style cpu" "$style_cpu" % "$(budget cpu_percent)"
  report "style wakeups" "$style_wakeups" "/s" "$(budget idle_wakeups_per_second)"
  report "style redraws" "$style_redraws" looks 0
  report "style memory" "$style_delta" MB "$(budget style_footprint_delta_mb)"
  # Each display's fade: its p95 against the factor times the nominal interval, and at least half the nominal frames.
  while IFS= read -r bench; do
    hz="$(sed -n 's/.*, \([0-9][0-9]*\) Hz,.*/\1/p' <<<"$bench")"
    p95="$(sed -n 's/.* p95 \([0-9.]*\) ms.*/\1/p' <<<"$bench")"
    ticks="$(sed -n 's/.* ticks \([0-9][0-9]*\)$/\1/p' <<<"$bench")"
    place="$(sed -n 's/.*display \([0-9][0-9]* of [0-9][0-9]*\),.*/\1/p' <<<"$bench")"
    limit="$(awk -v hz="$hz" -v f="$(budget style_frame_factor)" 'BEGIN { if (hz > 0) printf "%.1f", 1000 / hz * f }')"
    report "fade ${place// /-}" "$p95" ms "$limit"
    report_least "ticks ${place// /-}" "$ticks" ticks "$((hz / 2))"
  done <"$OUT/style-bench.txt"
  echo "launch signposts: median ${interval_ms:-?} ms from NookBarRuntime's start to the status item over $intervals launches"
  echo "launches (ms): $(tr '\n' ' ' <"$OUT/launches.txt")"
  echo "style: $(cat "$OUT/style.txt"); footprint $style_footprint_mb MB with it, $footprint_mb MB without"
} | tee "$OUT/summary.txt" | sed 's/^/measure: /'
grep -q ' fail$' "$OUT/summary.txt" && failed=1

[[ "$(real_listing)" == "$REAL_BEFORE" ]] || { echo "measure: FAIL: the real data folder changed" >&2; exit 1; }
[[ "$(defaults_hash)" == "$DEFAULTS_BEFORE" ]] || { echo "measure: FAIL: NookBar's real defaults changed" >&2; exit 1; }
if ((failed)); then
  echo "measure: FAIL: a budget failed or a reading is missing; see $OUT/summary.txt" >&2
  exit 1
fi
echo "measure: PASS"
