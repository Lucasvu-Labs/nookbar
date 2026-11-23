# shellcheck shell=bash
# The launch reading that scripts/smoke.sh checks (SPEC-FURL-2026-11-20-004), sourced by it and by
# scripts/check-launch-reading.sh. NookBarScanner starts no read after its 500 ms deadline (SCAN-02), which the first
# scan after a launch can miss on a Mac that runs many apps, and NookBar then reads the menu bar once more at once
# (SCAN-05): ScanSchedule starts that retry as soon as a scan ends with an app not reached, or with an app that timed
# out, as an app does when its first answer to a new NookBarScanner comes late (SPEC-FURL-2026-11-22-005), and every
# other scan waits behind it, so the retry is the copy's next scan line, but for the last reading of a run of arranging,
# which NookBar takes another way. A scan with neither gets no retry.
#
# launch_reading_of reads one copy's log lines on standard input, as `log show --style compact` prints them, and prints
# the first complete reading of the copy's launch: its first "Scan launch:" line when that says complete, or else the
# next scan line, when that is a "Scan retry:" that says complete. Otherwise it prints the launch line, so that a check
# for ", complete;" fails on it. It exits 1 while that may still change, before any launch line and while a launch line
# with an app not reached or an app timed out has no scan after it, and 0 once it is settled. It reads its input to the
# end, so that the writer never meets a closed pipe, which pipefail would take for a failure.
launch_reading_of() {
  awk '
    after != "" { next }
    /\] Scan [a-z-]+: / {
      if (launch == "") {
        if (index($0, "] Scan launch: ")) launch = $0
        next
      }
      if (index($0, "] Scan arranged: ")) next
      after = $0
    }
    END {
      if (launch == "") exit 1
      if (index(launch, ", complete;")) { print launch; exit 0 }
      if (index(after, "] Scan retry: ") && index(after, ", complete;")) { print after; exit 0 }
      print launch
      if (after == "" && (index(launch, " not-reached ") || index(launch, " timed-out "))) exit 1
      exit 0
    }
  '
}
