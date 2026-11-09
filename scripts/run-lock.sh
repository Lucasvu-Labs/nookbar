# shellcheck shell=bash
# The run lock. smoke.sh, snapshots.sh, measure.sh and probes.sh open NookBar copies or windows on this Mac's one
# menu bar, so only one of them runs at a time, whichever checkout or session starts it: each sources this file and
# calls take_run_lock before it opens, starts, kills or builds anything. The lock is a BSD flock (lockf(1)) on a file
# named after NookBar's bundle ID in the temporary folder macOS gives this user, which every checkout shares whatever
# TMPDIR says. The script's shell holds it on file descriptor 9 until the shell ends, so macOS releases it however the
# script ends, kill -9 included. A process the script starts inherits descriptor 9 and keeps the lock while it runs,
# as an app copy should; start a build with 9>&-, so that Xcode's daemons do not keep it. The file is never deleted:
# the holder writes its process ID, start time, script and checkout into it, so that a script that finds the lock
# held stops with exit 2 and names the holder; the file alone never stops anyone. NOOKBAR_RUN_LOCK_DIR puts the file
# in another folder, for scripts/check-run-lock.sh only.

RUN_LOCK_NAME="com.lucasvu-labs.nookbar.run.lock"

# Prints the lock file's path, or nothing when macOS gives this user no temporary folder.
run_lock_file() {
  local dir="${NOOKBAR_RUN_LOCK_DIR:-$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null || true)}"
  if [[ -n "$dir" ]]; then echo "${dir%/}/$RUN_LOCK_NAME"; fi
}

# Prints when process $1 started, as ps gives it in the C locale and in UTC, with its spaces squeezed, or nothing once
# it ended. Both sides read it alike whatever their own locale and time zone.
run_lock_started() {
  { LC_ALL=C TZ=UTC ps -o lstart= -p "$1" 2>/dev/null || true; } | awk '{ $1 = $1; print }'
}

# Takes the run lock for the rest of the script, or stops the script with exit 2 and one line that says why or who
# holds it; $1 is the prefix of the script's messages.
take_run_lock() {
  local prefix="$1" lock status=0 attempt key value pid="" start="" script="" checkout="" holder holders="" own_start
  lock="$(run_lock_file)"
  if [[ -z "$lock" ]]; then
    echo "$prefix: cannot take the run lock: macOS gives this user no temporary folder" >&2
    exit 2
  fi
  if ! { exec 9>>"$lock"; } 2>/dev/null; then
    echo "$prefix: cannot take the run lock: cannot open $lock" >&2
    exit 2
  fi
  # Read before the lock, so that the record follows the lock with no process started in between.
  own_start="$(run_lock_started "$$")"
  /usr/bin/lockf -s -t 0 9 || status=$?
  if ((status == 0)); then
    printf 'pid=%s\nstart=%s\nscript=%s\ncheckout=%s\n' "$$" "$own_start" "${0##*/}" "$PWD" >"$lock" 2>/dev/null || true
    return 0
  fi
  # lockf exits 75 (EX_TEMPFAIL) when another process holds the lock; anything else is its own error.
  if ((status != 75)); then
    echo "$prefix: cannot take the run lock: lockf exited $status on $lock" >&2
    exit 2
  fi
  # The holder writes its record just after it takes the lock: read it again for up to 1 s until it names a live
  # process, the same one that started then, so that a reused process ID is not taken for the holder.
  for ((attempt = 0; attempt < 10; attempt++)); do
    pid="" start="" script="" checkout=""
    while IFS='=' read -r key value; do
      case "$key" in
        pid) pid="$value" ;;
        start) start="$value" ;;
        script) script="$value" ;;
        checkout) checkout="$value" ;;
      esac
    done <"$lock"
    if [[ "$pid" =~ ^[0-9]+$ && -n "$start" && "$(run_lock_started "$pid")" == "$start" ]]; then
      echo "$prefix: the menu bar is in use by $script from $checkout (pid $pid, started $start UTC); try again once it has ended" >&2
      exit 2
    fi
    sleep 0.1
  done
  # The holder has ended, or none wrote a record: name the processes that still have the file open, this one aside.
  exec 9>&-
  for holder in $({ lsof -t -- "$lock" 2>/dev/null || true; } | sort -nu); do
    holders="${holders:+$holders, }$({ ps -o ucomm= -p "$holder" 2>/dev/null || true; } | awk '{ $1 = $1; print }') (pid $holder)"
  done
  if [[ -n "$script" && -n "$holders" ]]; then
    echo "$prefix: $script from $checkout (pid $pid) has ended, but processes it started still hold the run lock: $holders; try again once they have ended" >&2
  else
    echo "$prefix: another run holds the run lock $lock${holders:+, open in $holders}; try again once it has ended" >&2
  fi
  exit 2
}
