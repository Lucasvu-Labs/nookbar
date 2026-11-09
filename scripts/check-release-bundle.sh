#!/usr/bin/env bash
# Checks a Release bundle, as `make sign-check CONFIG=Release` runs it:
#   - no Mach-O file holds the name of an argument only Debug and measure builds read (ADR-FURL-2026-11-06-002), or
#     the messages of their drag recorder, which reads -NookBarDrags: an optimized build keeps a string of 15 bytes or
#     fewer inside its code, where `strings` cannot see it;
#   - outside NookBarScanner, no Mach-O file imports an AXUIElement or AXObserver call: only NookBarScanner reads
#     other apps through Accessibility (SCAN-01, ADR-FURL-2026-11-08-001), and NookBar's own permission check is
#     AXIsProcessTrusted.
# It names each file with what it found and exits 1, exits 2 when the bundle is missing, and 0 otherwise. Run on the
# Debug bundle, which has those arguments, it fails.
#   scripts/check-release-bundle.sh build/DerivedData/Build/Products/Release/NookBar.app
set -euo pipefail

app="${1:?usage: scripts/check-release-bundle.sh <NookBar.app>}"
[[ -d "$app/Contents/MacOS" ]] || {
  echo "check-release-bundle: no app bundle at $app" >&2
  exit 2
}

# The arguments of Debug and measure builds: the data folder, the second copy, the welcome window, snapshots, the
# restart check, the collapse after launch, recorded drags, S0's probes and the log redaction check.
DEBUG_ARGUMENTS='NookBar(DataFolder|SecondCopy|Onboarding|Snapshots|RestartAfterLaunch|CollapseAfterLaunch|Drags|Probe[A-Za-z]*|Log(Canary|Marker|Control)[A-Za-z]*)'
# What the drag recorder of Debug and measure builds logs (slice 5).
RECORDER_MESSAGES='Drags are recorded, not posted|Recorded a drag without posting it|Recorded a click without posting it'

failed=0
files=0
while IFS= read -r -d '' file; do
  file -b "$file" | grep -q 'Mach-O' || continue
  files=$((files + 1))
  found="$(strings -a "$file" | grep -oE "$DEBUG_ARGUMENTS" | sort -u | tr '\n' ' ' || true)"
  if [[ -n "${found// /}" ]]; then
    echo "check-release-bundle: $file holds the Debug-only arguments ${found% }" >&2
    failed=1
  fi
  # Not `grep -q`: with pipefail, `strings` stopped early by it would make the pipeline fail.
  recorder="$(strings -a "$file" | grep -oE "$RECORDER_MESSAGES" | sort -u | tr '\n' ';' || true)"
  if [[ -n "$recorder" ]]; then
    echo "check-release-bundle: $file holds the Debug-only drag recorder: ${recorder%;}" >&2
    failed=1
  fi
  case "$file" in
  */Contents/XPCServices/*) ;;
  *)
    imports="$(nm -u "$file" 2>/dev/null | grep -oE '_AX(UIElement|Observer)[A-Za-z]*' | sort -u | tr '\n' ' ' || true)"
    if [[ -n "${imports// /}" ]]; then
      echo "check-release-bundle: $file reads other apps through Accessibility: ${imports% }" >&2
      failed=1
    fi
    ;;
  esac
done < <(find "$app" -type f -print0)

((files > 0)) || {
  echo "check-release-bundle: no Mach-O file in $app" >&2
  exit 2
}
((failed == 0)) || exit 1
echo "check-release-bundle: $files Mach-O files hold no Debug-only argument, and only NookBarScanner calls AXUIElement"
