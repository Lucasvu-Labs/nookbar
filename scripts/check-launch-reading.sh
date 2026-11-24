#!/usr/bin/env bash
# make launch-reading-check: checks the launch reading that scripts/smoke.sh takes (scripts/launch-reading.sh,
# SPEC-FURL-2026-11-20-004) on log lines as `log show --style compact` prints them, written after NookBar's log of
# 2026-11-20, with no app and no log read. It fails unless launch_reading_of:
#   1. takes a launch line that says complete (R1.a);
#   2. takes the complete retry logged right after a launch line its deadline cut short (R1.b), also past lines that
#      are no scan and past the last reading of a run of arranging (R1.g);
#   3. keeps the launch line when the retry is partial too (R1.c, R3.c), when the next scan is not a retry (R1.d, R3.d),
#      or when the next scan has another trigger (R1.e), so that smoke's check for ", complete;" fails on it;
#   4. says to look again (exit 1) while a launch line with an app not reached (R1.f) or an app timed out (R3.b of
#      SPEC-FURL-2026-11-22-005) has no scan after it but the last reading of a run of arranging, and before any launch
#      line, and settles (exit 0) at once on a launch line with neither;
#   5. takes the complete retry after a launch line with an app timed out (R3.a), which NookBar now retries too.
#   make launch-reading-check
set -euo pipefail
cd -P "$(dirname "$0")/.."
# shellcheck source=scripts/launch-reading.sh
source scripts/launch-reading.sh

failures=0
checks=0
fail() {
  echo "launch-reading-check: FAIL: $*" >&2
  failures=$((failures + 1))
}

# A scan line of process 48264 as NookBar logs it: $1 the time, $2 the trigger, $3 the milliseconds, $4 complete or
# partial, $5 the outcomes.
scan() {
  echo "2026-11-20 $1 Df NookBar[48264:e7b2c0] [com.lucasvu-labs.nookbar:scanner] Scan $2: 18 items from 11 of 50 apps in $3 ms, $4; 9 of 9 named, 3 system, 0 by position, 6 NookBar's; zones: 0 always hidden, 0 hidden, 12 visible; outcomes: $5; scanner trusted; main menu bar on screen; layout hold: unsettled"
}
# A line of the same process that is no scan.
other() {
  echo "2026-11-20 $1 Df NookBar[48264:e7b2c0] [com.lucasvu-labs.nookbar:layout] Placed NookBar's 6 items: always-hidden-divider at 1742, always-hidden-extension at 1749, hidden-divider at 1756, hidden-filler at 1763, hidden-extension at 1770, icon at 1777"
}
# Its arguments, one per line.
lines() { printf '%s\n' "$@"; }

complete_launch="$(scan 18:04:41.993 launch 408 complete "read 11, no-extras-bar 39")"
cut_launch="$(scan 18:02:38.351 launch 521 partial "read 11, no-extras-bar 38, not-reached 1")"
cut_twice_launch="$(scan 16:32:05.517 launch 523 partial "read 9, no-extras-bar 39, not-reached 2")"
stalled_launch="$(scan 18:02:17.912 launch 496 partial "read 11, no-extras-bar 38, timed-out 1")"
failed_launch="$(scan 18:02:17.912 launch 488 partial "read 11, no-extras-bar 38, failed 1")"
complete_retry="$(scan 18:02:38.401 retry 32 complete "read 11, no-extras-bar 39")"
partial_retry="$(scan 16:32:05.761 retry 243 partial "read 10, no-extras-bar 40, timed-out 1")"
complete_settle="$(scan 18:03:03.410 settle 41 complete "read 11, no-extras-bar 39")"
complete_apps="$(scan 18:02:38.390 apps-launched 37 complete "read 11, no-extras-bar 39")"
arranged="$(scan 18:02:38.380 arranged 30 complete "read 11, no-extras-bar 39")"

# expect <case> <exit status> <line it must print>, with the copy's log lines on standard input.
expect() {
  local got status=0 problems=""
  checks=$((checks + 1))
  got="$(launch_reading_of)" || status=$?
  [[ "$status" == "$2" ]] || problems="exited $status, not $2"
  [[ "$got" == "$3" ]] || problems="${problems:+$problems; }took '${got#*] Scan }', not '${3#*] Scan }'"
  [[ -z "$problems" ]] || fail "$1: $problems"
}

expect "R1.a: a complete launch line" 0 "$complete_launch" <<<"$(lines "$(other 18:04:41.900)" "$complete_launch")"
expect "R1.b: the complete retry after a launch line cut short, past a line that is no scan" 0 "$complete_retry" \
  <<<"$(lines "$cut_launch" "$(other 18:02:38.360)" "$complete_retry" "$complete_settle")"
expect "R1.c: a partial retry keeps the launch line" 0 "$cut_twice_launch" \
  <<<"$(lines "$cut_twice_launch" "$partial_retry")"
expect "R3.d: a later scan that is no retry does not stand for a launch line with an app timed out" 0 \
  "$stalled_launch" <<<"$(lines "$stalled_launch" "$complete_settle")"
expect "R3.b: a launch line with an app timed out and no scan after it waits for its retry" 1 "$stalled_launch" \
  <<<"$stalled_launch"
expect "R3.a: the complete retry after a launch line with an app timed out" 0 "$complete_retry" \
  <<<"$(lines "$stalled_launch" "$(other 18:02:18.000)" "$complete_retry")"
expect "R3.c: a partial retry keeps a launch line with an app timed out" 0 "$stalled_launch" \
  <<<"$(lines "$stalled_launch" "$partial_retry")"
expect "a launch line with no app not reached or timed out settles at once" 0 "$failed_launch" <<<"$failed_launch"
expect "R1.e: a scan of another trigger after the launch line ends the look" 0 "$cut_launch" \
  <<<"$(lines "$cut_launch" "$complete_apps" "$complete_retry")"
expect "R1.f: a launch line cut short with no scan after it waits for its retry" 1 "$cut_launch" <<<"$cut_launch"
expect "R1.f: the last reading of a run of arranging is not the retry it waits for" 1 "$cut_launch" \
  <<<"$(lines "$cut_launch" "$arranged")"
expect "R1.g: the retry after the last reading of a run of arranging" 0 "$complete_retry" \
  <<<"$(lines "$cut_launch" "$arranged" "$complete_retry")"
expect "no launch line yet" 1 "" <<<"$(other 18:02:38.100)"

# A copy goes on logging after its retry, and smoke runs under pipefail: launch_reading_of reads its input to the end,
# so that `log show` never writes into a closed pipe, which pipefail would take for a failure, as `logged` notes.
checks=$((checks + 1))
status=0
got="$({
  lines "$cut_launch" "$complete_retry"
  for ((i = 0; i < 3000; i++)); do other 18:02:39.000; done
} 2>/dev/null | launch_reading_of)" || status=$?
[[ "$status" == 0 && "$got" == "$complete_retry" ]] ||
  fail "a long log after the retry, read through a pipe: exited $status, took '${got#*] Scan }'"

if ((failures > 0)); then
  echo "launch-reading-check: FAIL: $failures of $checks cases" >&2
  exit 1
fi
echo "launch-reading-check: ok: $checks cases"
