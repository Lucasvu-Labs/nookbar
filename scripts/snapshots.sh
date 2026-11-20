#!/usr/bin/env bash
# Draws NookBar's windows and lists its menus, in English and in Vietnamese, into build/snapshots/<lang>/: Settings'
# General, Permissions and About in light and dark, asking to reset, asking to restart, the restart note, About naming
# a set-aside data file, Permissions with one permission granted and one turned off, Open at login on, waiting for
# approval and failing, the welcome window's four steps, Settings › Menu Bar read, not allowed, stale, partial,
# reading and not answering, Menu Bar's Hiding section after an unclean session, out of order and with its other notices,
# Menu Bar's arrangement by zone, arranging, failed, unsettled with Restore and Keep This Layout and without leave to
# move items, Settings › Secondary Bar in light and dark and without Screen Recording or Accessibility, Settings ›
# Widgets, the secondary bar with members, in one scrolling row, empty and with its Accessibility notice, Quick Search with rows, with
# none matching and without Accessibility, Settings › Shortcuts plain, recording and with its problems, Settings ›
# Profiles plain in light and dark, switching, in Focus Mode, in Clean Setup, with its problems and with no profile
# yet, Settings › Menu Bar while the profile in use is locked, the six icon styles in light and dark, and Permissions
# naming NookBarScanner, the permission helper for Accessibility and for Screen Recording in light and dark, and read
# as allowed (SPEC-FURL-2026-11-18-007); the
# status menu with and without Allow Accessibility…, and with profiles. Read
# the PNGs to see the interface without clicking
# through it: the window server draws them through ScreenCaptureKit, which needs no permission for NookBar's own
# windows, and each .txt starts with `picture: window server`, or `picture: cacheDisplay` when NookBar had to draw the
# window itself, which leaves out Liquid Glass. Each language shows the windows near the bottom-left corner of the
# screen for about twenty seconds, then that copy quits. It adds no status item and writes none of NookBar's defaults,
# which this script checks afterwards. It first takes the run lock (scripts/run-lock.sh), and stops with exit 2,
# naming the holder, while smoke, snapshots, measure or probes runs from any checkout. The copy skips the single-copy
# check, but this script opens none while another NookBar runs, of any build: before each language it looks for one,
# a process named NookBar, as make smoke and make measure do, and stops with exit 2, naming it and keeping that
# language's earlier files, since the windows would land on screen during that copy's checks, such as another
# session's make probes or make smoke.
#   make snapshots
set -euo pipefail
cd -P "$(dirname "$0")/.."

APP_ID="com.lucasvu-labs.nookbar"
EXECUTABLE="$PWD/build/DerivedData/Build/Products/Debug/NookBar.app/Contents/MacOS/NookBar"
EXPECTED=(status-menu.txt status-menu-no-accessibility.txt status-menu-profiles.txt status-menu-quick-actions.txt main-menu.txt)
for picture in settings-general-light settings-general-dark settings-about-light settings-about-dark \
  settings-reset-question settings-restart-question settings-general-restart settings-about-notice \
  settings-permissions-light settings-permissions-dark settings-permissions-states settings-general-login-on \
  settings-general-login-approval settings-general-login-error welcome-1-about welcome-2-permissions \
  welcome-3-open-at-login welcome-4-settings welcome-2-permissions-dark settings-menu-bar-light \
  settings-menu-bar-dark settings-menu-bar-not-allowed settings-menu-bar-stale settings-menu-bar-partial \
  settings-menu-bar-reading settings-menu-bar-not-answering settings-permissions-scanner settings-menu-bar-unclean \
  settings-menu-bar-out-of-order settings-menu-bar-notices settings-menu-bar-items settings-menu-bar-arrangement settings-menu-bar-arrangement-dark \
  settings-menu-bar-arranging settings-menu-bar-arrange-failed settings-menu-bar-unsettled \
  settings-menu-bar-arrange-no-access settings-menu-bar-arrange-recorded settings-secondary-bar \
  settings-secondary-bar-dark settings-secondary-bar-no-access settings-widgets secondary-bar secondary-bar-scroll \
  secondary-bar-empty secondary-bar-notice secondary-bar-not-shown quick-search quick-search-empty quick-search-no-access settings-shortcuts \
  settings-shortcuts-recording settings-shortcuts-problems settings-profiles settings-profiles-dark \
  settings-profiles-switching settings-profiles-focus-mode settings-profiles-clean-setup settings-profiles-problems \
  settings-profiles-empty settings-menu-bar-locked icon-styles icon-styles-dark divider-gap-arrow divider-gap-arrow-dark \
  settings-menu-bar-gap-arrow settings-rules settings-rules-empty \
  settings-rules-unreadable settings-rules-editor settings-rules-editor-shell settings-rules-approve \
  settings-permissions-rules settings-menu-bar-displays settings-appearance settings-appearance-dark \
  settings-appearance-gradient settings-appearance-warning settings-appearance-opaque settings-appearance-per-display \
  settings-appearance-covered settings-advanced settings-advanced-applied style-overlays style-overlays-dark \
  settings-appearance-pills style-overlays-pills style-overlays-split quick-search-navigation settings-rules-editor-icon \
  settings-rules-applescript settings-rules-editor-applescript settings-rules-approve-script \
  permission-helper-accessibility permission-helper-screen-recording permission-helper-screen-recording-dark \
  permission-helper-read-as-allowed; do
  EXPECTED+=("$picture.png" "$picture.txt")
done

[[ -x "$EXECUTABLE" ]] || {
  echo "snapshots: no Debug build at $EXECUTABLE; run make build" >&2
  exit 2
}
# shellcheck source=scripts/run-lock.sh
source scripts/run-lock.sh
take_run_lock snapshots

# Every NookBar copy counts, Debug, measure or Release, with the check of make smoke and make measure (see above): a
# process named NookBar (pgrep -x matches the last part of argv[0]), not a build, codesign or a shell that only names
# NookBar's path.
stop_if_another_copy_runs() {
  local others
  others="$(pgrep -x NookBar | tr '\n' ' ' || true)"
  [[ -z "$others" ]] || {
    echo "snapshots: NookBar already runs (pid ${others% }); run make snapshots again once no other copy runs" >&2
    exit 2
  }
}

defaults_hash() { { defaults export "$APP_ID" - 2>/dev/null || true; } | shasum | cut -d ' ' -f 1; }
before="$(defaults_hash)"

for lang in en vi; do
  # Before each language: a copy may also have started while the English one ran.
  stop_if_another_copy_runs
  out="build/snapshots/$lang"
  mkdir -p "$out"
  rm -f "$out"/*.png "$out"/*.txt
  "$EXECUTABLE" -NookBarSnapshots "$PWD/$out" -AppleLanguages "($lang)" &
  pid=$!
  # About one picture a second: 88 pictures took some 93 s per language on 2026-11-13, so the limit leaves room.
  for ((i = 0; i < 1500; i++)); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.1
  done
  if kill -0 "$pid" 2>/dev/null; then
    kill -TERM "$pid"
    echo "snapshots: the $lang run did not finish within 150 s" >&2
    exit 1
  fi
  wait "$pid" || {
    echo "snapshots: the $lang run failed" >&2
    exit 1
  }
  for name in "${EXPECTED[@]}"; do
    [[ -s "$out/$name" ]] || {
      echo "snapshots: $out/$name is missing" >&2
      exit 1
    }
  done
  echo "snapshots: $lang in $out"
done

[[ "$(defaults_hash)" == "$before" ]] || {
  echo "snapshots: NookBar's defaults changed during the run" >&2
  exit 1
}
echo "snapshots: PASS"
