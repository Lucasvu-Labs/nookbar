#!/usr/bin/env bash
# make lock-check: checks the run lock that smoke.sh, snapshots.sh, measure.sh and probes.sh take (scripts/run-lock.sh),
# on copies of scripts/ in two temporary checkouts, A and B. One stand-in plays the Debug app, open and xcodebuild,
# which note their call and wait until the check lets them go, and pgrep, which finds no NookBar: nothing opens on the
# menu bar, Launch Services sees no bundle, and a NookBar that runs meanwhile changes nothing. The lock lives in a
# folder of its own (NOOKBAR_RUN_LOCK_DIR), so real runs neither see nor block the check. It fails unless:
#   1. of two runs started at once from A and B, exactly one reaches its first step that opens or builds, and the other
#      stops with exit 2 and names it (script, checkout, pid);
#   2. while each of the four holds the lock, each of the four (probes.sh also with --grants and with PROBE=guard) stops
#      within 2 s with exit 2 and one line that names the holder, from B and from A itself, before it opens, starts or
#      builds anything;
#   3. the lock is free once the holder has ended: normally, on SIGINT to its process group, on SIGTERM while the build
#      it started still runs, and on SIGKILL to its process group, after which the file still names the dead process
#      and the next run takes the lock over;
#   4. an app copy started by a script that was killed keeps the lock while it runs, and the line names both;
#   5. a lock file that names a live process which does not hold the lock stops nobody, and then names the new run;
#   6. a lock folder that does not exist stops a run with exit 2, and the lock's path does not depend on TMPDIR.
#   make lock-check
set -euo pipefail
cd -P "$(dirname "$0")/.."

ROOT="$(mktemp -d "${TMPDIR:-/tmp}/nookbar-lock-check.XXXXXX")"
ROOT="$(cd -P "$ROOT" && pwd)"
A="$ROOT/a"
B="$ROOT/b"
export NOOKBAR_RUN_LOCK_DIR="$ROOT/lock"
LOCK="$NOOKBAR_RUN_LOCK_DIR/com.lucasvu-labs.nookbar.run.lock"
SCRIPTS=(smoke snapshots measure probes)
# Runs started in the background and runs in the foreground live 26 hours apart, so that a holder still counts as
# live, and is named, whatever time zone each side has.
HOLDER_TZ=Etc/GMT+12
CONTENDER_TZ=Etc/GMT-14
failures=0
contenders=0
runs=()

fail() {
  echo "lock-check: FAIL: $*" >&2
  failures=$((failures + 1))
}
ok() { echo "lock-check: ok: $*"; }

# Whatever happens, every stand-in is let go, every run's process group ends, and the temporary checkouts go.
cleanup() {
  local name pid
  for name in ${runs[@]+"${runs[@]}"}; do touch "$ROOT/go-$name"; done
  sleep 0.2
  for name in ${runs[@]+"${runs[@]}"}; do
    pid="$(cat "$ROOT/pid-$name" 2>/dev/null || true)"
    if [[ -n "$pid" ]]; then kill -KILL -- "-$pid" 2>/dev/null || true; fi
  done
  rm -rf "$ROOT"
}
trap cleanup EXIT

mkdir -p "$NOOKBAR_RUN_LOCK_DIR" "$ROOT/bin"
# The stand-in. As open or xcodebuild it notes its call and its process ID, waits for its go file and fails, so that
# the script ends. As the Debug app it does the same under another name, so that no pgrep for NookBar's executable
# finds it while it waits, and exits 0. As pgrep it finds no NookBar and passes anything else to the real pgrep.
cat >"$ROOT/stand-in" <<'EOF'
#!/bin/bash
case "${0##*/}" in
  pgrep)
    case "$*" in *NookBar*) exit 1 ;; esac
    exec /usr/bin/pgrep "$@" ;;
  NookBar)
    echo "app $$" >>"$NOOKBAR_CHECK_EVENTS"
    exec -a nookbar-lock-check-app /bin/bash -c 'until [ -e "$1" ]; do sleep 0.05; done' _ "$NOOKBAR_CHECK_GO" ;;
  *)
    echo "${0##*/} $$" >>"$NOOKBAR_CHECK_EVENTS"
    until [ -e "$NOOKBAR_CHECK_GO" ]; do sleep 0.05; done
    exit 1 ;;
esac
EOF
chmod +x "$ROOT/stand-in"
for tool in open xcodebuild pgrep; do ln -s "$ROOT/stand-in" "$ROOT/bin/$tool"; done
for checkout in "$A" "$B"; do
  mkdir -p "$checkout/build/DerivedData/Build/Products/Debug/NookBar.app/Contents/MacOS"
  cp -R scripts "$checkout/scripts"
  ln -s "$ROOT/stand-in" "$checkout/build/DerivedData/Build/Products/Debug/NookBar.app/Contents/MacOS/NookBar"
done
export PATH="$ROOT/bin:$PATH"

# Starts scripts/$3.sh of checkout $2 in the background as run $1, leading a process group of its own, as a command
# typed in Terminal does, so that it gets SIGINT as Ctrl-C sends it. Its stand-ins note their calls in events-$1 and
# wait for go-$1, which a fourth argument `go` creates beforehand. A subshell waits for the script and writes its exit
# status to status-$1, and takes bash's report of a script that a signal ended. Both start with job control on: bash
# without it starts a background command with SIGINT ignored, and a script cannot undo that.
start_run() {
  runs+=("$1")
  : >"$ROOT/events-$1"
  if [[ "${4:-}" == go ]]; then touch "$ROOT/go-$1"; fi
  set -m
  (
    set -m
    NOOKBAR_CHECK_EVENTS="$ROOT/events-$1" NOOKBAR_CHECK_GO="$ROOT/go-$1" TZ="$HOLDER_TZ" \
      "$2/scripts/$3.sh" >"$ROOT/out-$1" 2>&1 </dev/null &
    echo "$!" >"$ROOT/pid-$1"
    status=0
    wait "$!" || status=$?
    echo "$status" >"$ROOT/status-$1"
  ) 2>/dev/null &
  set +m
  until [[ -s "$ROOT/pid-$1" ]]; do sleep 0.01; done
}
pid_of() { cat "$ROOT/pid-$1"; }
# Whether process $1 runs; a zombie has ended.
alive() {
  local state
  state="$(ps -o stat= -p "$1" 2>/dev/null || true)"
  [[ -n "$state" && "$state" != Z* ]]
}
# Whether run $1 has reached its first step that opens or builds.
reached() { [[ -s "$ROOT/events-$1" ]]; }
# Waits up to 10 s until run $1 has reached its first step that opens or builds, or its script has ended.
settle() {
  local i
  for ((i = 0; i < 100; i++)); do
    if reached "$1" || ! alive "$(pid_of "$1")"; then return 0; fi
    sleep 0.1
  done
}
# Waits up to 10 s until the script of run $1 has ended; sets STATUS.
ended() {
  local i
  for ((i = 0; i < 100; i++)); do
    if [[ -s "$ROOT/status-$1" ]]; then break; fi
    sleep 0.1
  done
  STATUS="$(cat "$ROOT/status-$1" 2>/dev/null || echo "none: still running after 10 s")"
}
# Lets run $1's stand-ins go and waits for its script to end; sets STATUS.
finish() {
  touch "$ROOT/go-$1"
  ended "$1"
}
# Whether the lock is free: a subshell takes it, and lets it go as it ends.
lock_free() { (exec 9>>"$LOCK" && /usr/bin/lockf -s -t 0 9) 2>/dev/null; }
# Waits up to 2 s until the lock is free.
wait_free() {
  local i
  for ((i = 0; i < 20; i++)); do
    if lock_free; then return 0; fi
    sleep 0.1
  done
  return 1
}
# Fails unless the lock is free as scenario $1 begins, so that what one scenario leaves behind does not spoil the next.
free_before() { wait_free || fail "the lock was still held as $1 began"; }
# Runs scripts/$2.sh of checkout $1, with any further arguments, in the foreground with its stand-ins let go
# beforehand, so that nothing waits; sets STATUS, SECS, OUT (what it printed) and REACHED (the calls its stand-ins noted).
contend() {
  local name="contender-$((contenders += 1))" started=$SECONDS
  : >"$ROOT/events-$name"
  touch "$ROOT/go-$name"
  STATUS=0
  NOOKBAR_CHECK_EVENTS="$ROOT/events-$name" NOOKBAR_CHECK_GO="$ROOT/go-$name" TZ="$CONTENDER_TZ" \
    "$1/scripts/$2.sh" "${@:3}" >"$ROOT/out-$name" 2>&1 </dev/null || STATUS=$?
  SECS=$((SECONDS - started))
  OUT="$(cat "$ROOT/out-$name")"
  REACHED="$(cat "$ROOT/events-$name")"
}
# Fails unless the last contender, $1, stopped within 2 s (whole seconds of SECONDS, so under 3 s) with exit 2 and one
# line, prefixed $2, that names script $3 from checkout $4 as process $5, before any step that opens or builds.
stopped_by() {
  if [[ "$STATUS" == 2 && -z "$REACHED" && "$SECS" -le 2 && "$OUT" != *$'\n'* &&
    "$OUT" == "$2: the menu bar is in use by $3 from $4 (pid $5, started "*"); try again once it has ended" ]]; then
    return 0
  fi
  fail "$1: exit $STATUS after ${SECS} s, reached '${REACHED//$'\n'/; }', said: ${OUT//$'\n'/ | }"
  return 1
}
# The start time run-lock.sh writes for process $1 (run_lock_started there).
started() { { LC_ALL=C TZ=UTC ps -o lstart= -p "$1" 2>/dev/null || true; } | awk '{ $1 = $1; print }'; }

# 1. Two runs started at once: the same script, then two others, then measure, which builds before anything else.
race() { # round, script from A, script from B
  local x="race-$1-a" y="race-$1-b" winner loser wscript wcheckout wpid
  free_before "race $1"
  start_run "$x" "$A" "$2"
  start_run "$y" "$B" "$3"
  settle "$x"
  settle "$y"
  if reached "$x" && reached "$y"; then
    fail "race $1: $2.sh from A and $3.sh from B started at once, and both ran"
  elif reached "$x" || reached "$y"; then
    if reached "$x"; then winner=$x loser=$y wscript=$2 wcheckout=$A; else winner=$y loser=$x wscript=$3 wcheckout=$B; fi
    wpid="$(pid_of "$winner")"
    finish "$loser"
    if [[ "$STATUS" == 2 && "$(cat "$ROOT/out-$loser")" == *"the menu bar is in use by $wscript.sh from $wcheckout (pid $wpid, started "* ]]; then
      ok "race $1: of $2.sh from A and $3.sh from B started at once, $wscript.sh from $wcheckout ran and the other stopped with exit 2 naming it"
    else
      fail "race $1: the run that lost exited $STATUS and said: $(cat "$ROOT/out-$loser")"
    fi
  else
    fail "race $1: neither ran: $(cat "$ROOT/out-$x") | $(cat "$ROOT/out-$y")"
  fi
  finish "$x"
  finish "$y"
}
race 1 snapshots snapshots
race 2 smoke probes
race 3 measure snapshots

# 2. Each script holds the lock in turn while each one tries.
for holder in "${SCRIPTS[@]}"; do
  free_before "the turn of $holder.sh"
  start_run "hold-$holder" "$A" "$holder"
  settle "hold-$holder"
  if ! reached "hold-$holder"; then
    fail "$holder.sh from A did not reach its first step that opens or builds: $(cat "$ROOT/out-hold-$holder")"
    finish "hold-$holder"
    continue
  fi
  hpid="$(pid_of "hold-$holder")"
  stops=0
  for contender in "${SCRIPTS[@]}"; do
    contend "$B" "$contender"
    if stopped_by "$contender.sh from B while $holder.sh from A held the lock" "$contender" "$holder.sh" "$A" "$hpid"; then
      stops=$((stops + 1))
    fi
  done
  contend "$A" snapshots
  if stopped_by "snapshots.sh from A while $holder.sh from A held the lock" snapshots "$holder.sh" "$A" "$hpid"; then
    stops=$((stops + 1))
  fi
  # probes.sh in its other modes: make probe-grants, and PROBE=guard.
  contend "$B" probes --grants
  if stopped_by "probes.sh --grants from B while $holder.sh from A held the lock" probes "$holder.sh" "$A" "$hpid"; then
    stops=$((stops + 1))
  fi
  export PROBE=guard
  contend "$B" probes
  unset PROBE
  if stopped_by "probes.sh with PROBE=guard from B while $holder.sh from A held the lock" probes "$holder.sh" "$A" "$hpid"; then
    stops=$((stops + 1))
  fi
  if ((stops == 7)); then
    ok "while $holder.sh from A held the lock, smoke, snapshots, measure and probes (also --grants and PROBE=guard) from B and snapshots from A each stopped with exit 2 naming it"
  fi
  finish "hold-$holder"
done

# 3. The lock is free once its holder has ended, however it ends.
free_before "the normal end"
start_run end-normal "$A" snapshots
settle end-normal
finish end-normal
start_run next-normal "$B" smoke go
settle next-normal
if reached end-normal && reached next-normal; then
  ok "once snapshots.sh from A had ended, smoke.sh from B took the lock"
else
  fail "after snapshots.sh from A ended, smoke.sh from B did not run: $(cat "$ROOT/out-next-normal")"
fi
finish next-normal

free_before "the SIGINT case"
start_run end-int "$A" smoke
settle end-int
kill -INT -- "-$(pid_of end-int)" 2>/dev/null || true
if reached end-int && wait_free; then
  ok "SIGINT to the process group of smoke.sh freed the lock within 2 s"
else
  fail "SIGINT to the process group of smoke.sh did not free the lock within 2 s: $(cat "$ROOT/out-end-int")"
fi
finish end-int

free_before "the SIGTERM case"
start_run end-term "$A" measure
settle end-term
build="$(awk '{ print $2; exit }' "$ROOT/events-end-term")"
kill -TERM "$(pid_of end-term)" 2>/dev/null || true
if reached end-term && wait_free && alive "$build"; then
  ok "SIGTERM to measure.sh freed the lock within 2 s while its build still ran"
else
  fail "SIGTERM to measure.sh did not free the lock within 2 s while its build ran: $(cat "$ROOT/out-end-term")"
fi
finish end-term

free_before "the SIGKILL case"
start_run end-kill "$A" probes
settle end-kill
killed="$(pid_of end-kill)"
kill -KILL -- "-$killed" 2>/dev/null || true
finish end-kill
recorded="$(grep -x "pid=$killed" "$LOCK" || true)"
start_run next-kill "$B" snapshots go
settle next-kill
finish next-kill
if reached end-kill && [[ -n "$recorded" ]] && reached next-kill && grep -qx "pid=$(pid_of next-kill)" "$LOCK"; then
  ok "after SIGKILL to the process group of probes.sh, the lock file still named it, and snapshots.sh from B took the lock over"
else
  fail "after SIGKILL to probes.sh, the lock was not taken over as expected: $(cat "$ROOT/out-next-kill")"
fi

# 4. An app copy keeps the lock after the script that started it was killed.
free_before "the app copy case"
start_run orphan "$A" snapshots
settle orphan
orphan="$(pid_of orphan)"
app="$(awk '{ print $2; exit }' "$ROOT/events-orphan")"
kill -KILL "$orphan" 2>/dev/null || true
ended orphan
contend "$B" smoke
if reached orphan && [[ "$STATUS" == 2 && -z "$REACHED" &&
  "$OUT" == "smoke: snapshots.sh from $A (pid $orphan) has ended, but processes it started still hold the run lock: "*"(pid $app)"*"; try again once they have ended" ]]; then
  ok "while the app copy of a killed snapshots.sh ran, smoke.sh stopped with exit 2 naming both"
else
  fail "while the app copy of a killed snapshots.sh ran, smoke.sh exited $STATUS and said: $OUT"
fi
touch "$ROOT/go-orphan"
if wait_free; then ok "the lock was free once that app copy ended"; else fail "the lock stayed held after that app copy ended"; fi

# 5. A lock file that names a live process which does not hold the lock.
free_before "the stale record case"
printf 'pid=%s\nstart=%s\nscript=smoke.sh\ncheckout=%s\n' "$$" "$(started "$$")" "$A" >"$LOCK"
contend "$B" snapshots
if [[ "$STATUS" != 2 && -n "$REACHED" ]] && grep -qx "script=snapshots.sh" "$LOCK" && grep -qx "checkout=$B" "$LOCK" &&
  ! grep -qx "pid=$$" "$LOCK"; then
  ok "a lock file naming a live process that does not hold the lock stopped nobody, and then named the new run"
else
  fail "a lock file naming a live process that does not hold the lock stopped snapshots.sh: $OUT"
fi

# 6. A lock folder that does not exist, and the lock's path whatever TMPDIR says.
export NOOKBAR_RUN_LOCK_DIR="$ROOT/missing"
contend "$B" snapshots
export NOOKBAR_RUN_LOCK_DIR="$ROOT/lock"
if [[ "$STATUS" == 2 && -z "$REACHED" && "$OUT" == "snapshots: cannot take the run lock: cannot open $ROOT/missing/"* ]]; then
  ok "a lock folder that does not exist stopped snapshots.sh with exit 2"
else
  fail "a lock folder that does not exist: snapshots.sh exited $STATUS and said: $OUT"
fi
expected="$(getconf DARWIN_USER_TEMP_DIR)"
expected="${expected%/}/com.lucasvu-labs.nookbar.run.lock"
paths=""
for tmp in /tmp "$ROOT"; do
  paths="$paths $(env -u NOOKBAR_RUN_LOCK_DIR TMPDIR="$tmp/" bash -c 'source scripts/run-lock.sh && run_lock_file' 2>/dev/null || true)"
done
if [[ "$paths" == " $expected $expected" ]]; then
  ok "the lock is $expected whatever TMPDIR says"
else
  fail "the lock's path is not $expected with two values of TMPDIR:$paths"
fi

if ((failures)); then
  echo "lock-check: FAIL: $failures check(s) failed" >&2
  exit 1
fi
echo "lock-check: PASS"
