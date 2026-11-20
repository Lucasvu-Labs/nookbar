#!/usr/bin/env bash
# Measures the S0 gates of docs/specs/nookbar-v1.md on this Mac (SPEC-FURL-2026-11-03-003) and writes one result per gate
# into build/probes/. PROBE=G1,G2 picks gates, PROBE=guard asks the target check alone, PROBE=G6-activate tries the
# concealer's assertion while the owner watches, PROBE=G8-press waits 30 s for the owner to press ⌃⌥⇧⌘K once, and
# PROBE=G10 measures how the menu bar lays out NookBar's collapsed pairs in the app in front, then in each app the owner
# brings to the front within 45 s (SPEC-FURL-2026-11-09-002), and PROBE=G11 measures which pair lengths hide the items on
# both displays' menu bars, with each display in use in turn, asking the owner for one click on the desktop of each
# display it needs in use (SPEC-FURL-2026-11-19-005).
# In every mode it first takes the run lock (scripts/run-lock.sh), and stops with exit 2, naming the holder, while
# smoke, snapshots, measure or probes runs from any checkout. Then, in every mode too, while another NookBar of any
# build runs, it stops with exit 2 and names it before it opens anything, the preflight copy included, since that copy
# would take the probes' items for its own. It counts processes named NookBar (pgrep -x matches the last part of
# argv[0]), so a build, codesign or a shell that only names NookBar's path does not stop it.
# It measures only when Bartender is not running, the Debug build has Accessibility and Screen Recording, and the
# main display's menu bar is on screen with another app's item on it (a full-screen video hides it), naming every
# condition that is missing. It opens the Debug build through Launch Services, so that macOS checks
# NookBar's own permissions rather than this terminal's, and checks that NookBar's defaults are as they were and that no
# Debug copy is left running.
#   make probes
#   make probe-grants   the owner's: macOS asks for both permissions once
set -euo pipefail
cd -P "$(dirname "$0")/.."

APP_ID="com.lucasvu-labs.nookbar"
BUNDLE="$PWD/build/DerivedData/Build/Products/Debug/NookBar.app"
EXECUTABLE="$BUNDLE/Contents/MacOS/NookBar"
OUT="$PWD/build/probes"
GATES=(G1 G2 G3 G4 G5 G6 G7 G8 G9)
SELECTION="${PROBE:-}"

[[ -x "$EXECUTABLE" ]] || {
  echo "probes: cannot measure: there is no Debug build at $BUNDLE (make build)" >&2
  exit 2
}
# shellcheck source=scripts/run-lock.sh
source scripts/run-lock.sh
take_run_lock probes
# Every NookBar copy counts, Debug or not, in every mode (see above).
others="$(pgrep -x NookBar | tr '\n' ' ' || true)"
[[ -z "$others" ]] || {
  echo "probes: NookBar already runs (pid ${others% }); quit it first (make kill quits the Debug build)" >&2
  exit 2
}
mkdir -p "$OUT"

# Opens the Debug build through Launch Services and waits for it to quit; its output goes to files in build/probes.
launch() { open -n -W -g --stdout "$OUT/app.out" --stderr "$OUT/app.err" "$BUNDLE" --args -NookBarProbeFolder "$OUT" "$@"; }

# Prints the value at a key path of a JSON file: field <file> <key>...
field() {
  python3 -I - "$@" <<'PY'
import json, sys
value = json.load(open(sys.argv[1]))
for key in sys.argv[2:]:
    value = value[key]
print(str(value).lower() if isinstance(value, bool) else value)
PY
}

debug_copies() { pgrep -f "^${EXECUTABLE}( |\$)" || true; }
# Asks every Debug copy to stop, then kills the ones still running 2 s later; never another NookBar copy.
stop_debug_copies() {
  for pid in $(debug_copies); do kill -TERM "$pid" 2>/dev/null || true; done
  sleep 2
  for pid in $(debug_copies); do kill -KILL "$pid" 2>/dev/null || true; done
}
# Adds to `missing` each condition that preflight.json reports as not met.
preflight_missing() {
  [[ "$(field "$OUT/preflight.json" accessibility)" == true ]] ||
    missing+=("Accessibility is not granted to the Debug build (the owner runs make probe-grants)")
  [[ "$(field "$OUT/preflight.json" screenRecording)" == true ]] ||
    missing+=("Screen Recording is not granted to the Debug build (the owner runs make probe-grants)")
  # Read only with both permissions; without one of them the lines above already name what is missing. G11 alone may
  # start with another display in use, whose menu bar then holds the items (SPEC-FURL-2026-11-19-005).
  local bar_key=mainMenuBarShown
  [[ "${SELECTION:-}" == G11 ]] && bar_key=anyMenuBarShown
  [[ "$(field "$OUT/preflight.json" "$bar_key")" == true ]] ||
    [[ "$(field "$OUT/preflight.json" accessibility)" != true || "$(field "$OUT/preflight.json" screenRecording)" != true ]] ||
    missing+=("the main display's menu bar is hidden or shows no other app's item; leave full screen there first")
}
defaults_hash() { { defaults export "$1" - 2>/dev/null || true; } | shasum | cut -d ' ' -f 1; }

if [[ "${1:-}" == --grants ]]; then
  echo "probe-grants: macOS now asks for Accessibility and Screen Recording for the Debug build. Turn NookBar on in"
  echo "probe-grants: System Settings > Privacy & Security > Accessibility and > Screen & System Audio Recording; if NookBar"
  echo "probe-grants: is missing from a list, add $BUNDLE with +."
  open -n -W "$BUNDLE" --args -NookBarProbeGrants YES
  # Screen Recording applies from the next launch, so a fresh copy reads both.
  rm -f "$OUT/preflight.json"
  launch -NookBarProbePreflightOnly YES
  state() { [[ "$(field "$OUT/preflight.json" "$1")" == true ]] && echo on || echo off; }
  echo "probe-grants: Accessibility $(state accessibility), Screen Recording $(state screenRecording)"
  exit 0
fi

if [[ "$SELECTION" == guard ]]; then
  rm -f "$OUT/guard.json"
  launch -NookBarProbeOnly guard
  [[ -s "$OUT/guard.json" ]] || {
    echo "probes: guard.json is missing; see $OUT/app.err" >&2
    exit 1
  }
  echo "probes: guard refused=$(field "$OUT/guard.json" measurements refused)"
  exit 0
fi

missing=()
pgrep -f '/Bartender[^/]*\.app/Contents/MacOS/' >/dev/null && missing+=("Bartender runs; quit it while the probes measure")
rm -f "$OUT/preflight.json"
launch -NookBarProbePreflightOnly YES
[[ -s "$OUT/preflight.json" ]] || {
  echo "probes: the Debug build wrote no preflight.json; see $OUT/app.err" >&2
  exit 1
}
preflight_missing
if ((${#missing[@]})); then
  echo "probes: cannot measure:" >&2
  printf '  - %s\n' "${missing[@]}" >&2
  exit 2
fi

selected="${SELECTION:-$(
  IFS=,
  echo "${GATES[*]}"
)}"
IFS=, read -r -a wanted <<<"$selected"
# Every run ends with the restore check, so its result is always expected, once.
[[ " ${wanted[*]} " == *" restore "* ]] || wanted+=(restore)
for name in "${wanted[@]}"; do rm -f "$OUT/$name.json"; done
rm -f "$OUT/summary.txt" "$OUT/G10-watching" "$OUT/G11-switch"
# G11 runs about a minute and a half with up to three 45 s prompts, so the run may take 360 s when it is named (D5).
steps=1800
[[ ",$selected," == *",G11,"* ]] && steps=3600
before="$(defaults_hash "$APP_ID")"
control_center_before="$(defaults_hash com.apple.controlcenter)"

launch -NookBarProbeOnly "$selected" &
opener=$!
# Launch Services owns the Debug copy, outside this shell's process group, so an interrupted script stops it itself.
trap 'echo "probes: interrupted; stopping the Debug copies" >&2; stop_debug_copies; exit 130' INT TERM HUP
prompted=""
switch_asked=""
for ((i = 0; i < steps; i++)); do
  kill -0 "$opener" 2>/dev/null || break
  # G10 writes its marker once it has measured the app in front (D4).
  if [[ -z "$prompted" && -e "$OUT/G10-watching" ]]; then
    echo "probes: G10 now watches for 45 s: bring Finder to the front for a few seconds, then an app with long menus"
    prompted=1
  fi
  # G11 writes one line, "<n> display <d> (<w> pt)", each time it needs the owner's click (D2).
  if [[ -e "$OUT/G11-switch" ]]; then
    asked="$(head -n 1 "$OUT/G11-switch" 2>/dev/null || true)"
    if [[ -n "$asked" && "$asked" != "$switch_asked" ]]; then
      echo "probes: G11: click once on a window or the desktop of ${asked#* }, not on its menu bar, then keep hands off"
      switch_asked="$asked"
    fi
  fi
  sleep 0.1
done
if kill -0 "$opener" 2>/dev/null; then
  echo "probes: the run took longer than $((steps / 10)) s; stopping the Debug copies" >&2
  stop_debug_copies
fi
wait "$opener" 2>/dev/null || true
trap - INT TERM HUP

# The measuring copy checks the conditions again and stops before any probe when one went missing since the
# preflight; it rewrote preflight.json, and `open` does not pass on its exit status.
measured=0
for name in "${wanted[@]}"; do [[ -s "$OUT/$name.json" ]] && measured=1; done
if ((measured == 0)) && [[ -s "$OUT/preflight.json" ]]; then
  missing=()
  preflight_missing
  if ((${#missing[@]})); then
    echo "probes: the Debug build stopped before measuring:" >&2
    printf '  - %s\n' "${missing[@]}" >&2
    exit 2
  fi
fi

status=0
leftover="$(debug_copies | tr '\n' ' ')"
[[ -z "$leftover" ]] || {
  echo "probes: Debug copies still run after the run: ${leftover% }" >&2
  status=1
}
for name in "${wanted[@]}"; do
  if [[ -s "$OUT/$name.json" ]]; then
    printf 'probes: %-12s %-8s %s\n' "$name" "$(field "$OUT/$name.json" verdict)" "$(field "$OUT/$name.json" reason)"
  else
    echo "probes: $name: no result" >&2
    status=1
  fi
done
if [[ -s "$OUT/restore.json" && "$(field "$OUT/restore.json" verdict)" != yes ]]; then status=1; fi
[[ "$(defaults_hash "$APP_ID")" == "$before" ]] || {
  echo "probes: NookBar's defaults changed during the run" >&2
  status=1
}
[[ "$(defaults_hash com.apple.controlcenter)" == "$control_center_before" ]] ||
  echo "probes: note: Control Center's preferences changed during the run (read only; NookBar never writes them)"
if ((status == 0)); then echo "probes: PASS"; fi
exit "$status"
