#!/usr/bin/env bash
# Checks a Release bundle, as `make sign-check CONFIG=Release` runs it:
#   - no Mach-O file holds an argument only Debug and measure builds read (ADR-FURL-2026-11-06-002): its name, or for
#     a name of 15 bytes or fewer, which an optimized build keeps inside its code where `strings` cannot see it, one
#     of its stand-ins; DebugArgumentTests fails when the code reads or passes an argument this script cannot see;
#   - outside NookBarScanner, no Mach-O file imports an AXUIElement or AXObserver call: only NookBarScanner reads
#     other apps through Accessibility (SCAN-01, ADR-FURL-2026-11-10-003), and NookBar's own permission check is
#     AXIsProcessTrusted;
#   - the App Intents metadata the build extracts into the bundle names NookBarFocusFilter, since macOS offers NookBar's
#     Focus filter in System Settings › Focus only through it (PROF-03, D6 of SPEC-FURL-2026-11-09-010);
#   - the Info.plist registers exactly the URL scheme nookbar and turns AppleScript on with NookBar.sdef, which the
#     bundle holds, which sdef.dtd accepts and which has the five commands; the App Intents metadata names the four
#     automation intents, the item intent, ProfileEntity and ItemEntity, and at least two App Shortcuts (R7 of
#     SPEC-FURL-2026-11-10-003);
#   - the app's signature carries the Location entitlement, which a Release build with the Hardened Runtime needs for
#     its Wi-Fi rules (finding 7), and its Info.plist the three usage descriptions macOS shows when NookBar asks for
#     Location or Bluetooth, in English and, in vi.lproj/InfoPlist.strings, in Vietnamese (D9 of
#     SPEC-FURL-2026-11-09-013);
#   - the app's signature carries the Apple Events entitlement its AppleScript rules need under the Hardened Runtime,
#     and its Info.plist NSAppleEventsUsageDescription in both languages, which macOS shows when it asks for Automation
#     (PERM-07, R5 of SPEC-FURL-2026-11-10-006, ADR-FURL-2026-11-10-004).
# It names each file with what it found and exits 1; it exits 2 when the bundle is missing or holds no Mach-O file, or
# when `strings`, `nm` or `grep` fails on one of them, and 0 otherwise. Run on the Debug bundle, which has those
# arguments, it fails.
#   scripts/check-release-bundle.sh build/DerivedData/Build/Products/Release/NookBar.app
set -euo pipefail

app="${1:?usage: scripts/check-release-bundle.sh <NookBar.app>}"
[[ -d "$app/Contents/MacOS" ]] || {
  echo "check-release-bundle: no app bundle at $app" >&2
  exit 2
}

# The arguments of Debug and measure builds: the data folder, the second copy, the welcome window, snapshots, the
# restart check, the collapse after launch, recorded drags, S0's probes, the log redaction check and the hotkey bench.
DEBUG_ARGUMENTS='NookBar(DataFolder|SecondCopy|Onboarding|Snapshots|RestartAfterLaunch|CollapseAfterLaunch|Drags|Probe[A-Za-z]*|Log(Canary|Marker|Control)[A-Za-z]*|HotkeyBench|StyleBench)'
# An optimized build keeps a string of 15 bytes or fewer inside its code, where `strings` cannot see it, so each
# argument with such a name has stand-ins here, as 'name=text|text': text of 16 bytes or more, compiled beside its read,
# that this script looks for as it is.
STAND_INS=(
  # The recorder of Debug and measure builds (slices 5 and 6), which runs unless they get -NookBarDrags post.
  'NookBarDrags=Drags are recorded, not posted|Recorded a drag without posting it|Recorded a click without posting it'
)

# A Mach-O file the check cannot read could hold anything: stop rather than pass it.
unreadable() {
  echo "check-release-bundle: $1 cannot read $2" >&2
  exit 2
}

# search <text> <grep options...>: sets FOUND to the distinct lines grep finds in <text>, one per line. Finding nothing
# is no error, but a grep that fails stops the check. Pipes, not here-strings, which bash 3.2 writes to a temporary
# file that may fail.
search() {
  local input="$1" lines status=0
  shift
  lines="$(printf '%s\n' "$input" | grep "$@")" || status=$?
  ((status <= 1)) || unreadable grep "$file"
  FOUND="$(printf '%s\n' "$lines" | sort -u)"
}

failed=0
files=0
while IFS= read -r -d '' file; do
  # Not `file | grep -q`: with pipefail, a `file` cut short by grep would fail the pipeline and skip the file.
  [[ "$(file -b "$file")" == *Mach-O* ]] || continue
  files=$((files + 1))
  text="$(strings -a "$file")" || unreadable strings "$file"
  search "$text" -oE "$DEBUG_ARGUMENTS"
  if [[ -n "$FOUND" ]]; then
    echo "check-release-bundle: $file holds the Debug-only arguments ${FOUND//$'\n'/ }" >&2
    failed=1
  fi
  for stand_in in ${STAND_INS[@]+"${STAND_INS[@]}"}; do
    patterns=()
    rest="${stand_in#*=}"
    while [[ -n "$rest" ]]; do
      patterns+=(-e "${rest%%|*}")
      if [[ "$rest" == *"|"* ]]; then rest="${rest#*|}"; else rest=""; fi
    done
    search "$text" -oF "${patterns[@]}"
    if [[ -n "$FOUND" ]]; then
      echo "check-release-bundle: $file holds the Debug-only argument ${stand_in%%=*}" \
        "through its stand-in: ${FOUND//$'\n'/;}" >&2
      failed=1
    fi
  done
  case "$file" in
  */Contents/XPCServices/*) ;;
  *)
    symbols="$(nm -u "$file" 2>/dev/null)" || unreadable nm "$file"
    search "$symbols" -oE '_AX(UIElement|Observer)[A-Za-z]*'
    if [[ -n "$FOUND" ]]; then
      echo "check-release-bundle: $file reads other apps through Accessibility: ${FOUND//$'\n'/ }" >&2
      failed=1
    fi
    ;;
  esac
done < <(find "$app" -type f -print0)

((files > 0)) || {
  echo "check-release-bundle: no Mach-O file in $app" >&2
  exit 2
}
metadata="$app/Contents/Resources/Metadata.appintents/extract.actionsdata"
if [[ ! -f "$metadata" ]]; then
  echo "check-release-bundle: $app has no App Intents metadata, so macOS offers no Focus filter of NookBar's" >&2
  failed=1
else
  status=0
  grep -q 'NookBarFocusFilter' "$metadata" || status=$?
  ((status <= 1)) || unreadable grep "$metadata"
  if ((status == 1)); then
    echo "check-release-bundle: the App Intents metadata of $app names no NookBarFocusFilter" >&2
    failed=1
  fi
fi
entitlements="$(codesign -d --entitlements - --xml "$app" 2>/dev/null)" || unreadable codesign "$app"
if ! grep -q 'com.apple.security.personal-information.location' <<<"$entitlements"; then
  echo "check-release-bundle: $app is not signed with the Location entitlement its Wi-Fi rules need" >&2
  failed=1
fi
if ! grep -q 'com.apple.security.automation.apple-events' <<<"$entitlements"; then
  echo "check-release-bundle: $app is not signed with the Apple Events entitlement its AppleScript rules need" >&2
  failed=1
fi
for key in NSLocationUsageDescription NSLocationWhenInUseUsageDescription NSBluetoothAlwaysUsageDescription \
  NSAppleEventsUsageDescription; do
  if ! /usr/libexec/PlistBuddy -c "Print :$key" "$app/Contents/Info.plist" >/dev/null 2>&1; then
    echo "check-release-bundle: the Info.plist of $app has no $key" >&2
    failed=1
  fi
  if ! plutil -extract "$key" raw -o - "$app/Contents/Resources/vi.lproj/InfoPlist.strings" >/dev/null 2>&1; then
    echo "check-release-bundle: $app has no Vietnamese $key" >&2
    failed=1
  fi
done
info="$app/Contents/Info.plist"
plist() {
  plutil -extract "$1" raw -o - "$2" 2>/dev/null || true
}
if [[ "$(plist CFBundleURLTypes "$info")" != 1 || "$(plist CFBundleURLTypes.0.CFBundleURLSchemes "$info")" != 1 ||
  "$(plist CFBundleURLTypes.0.CFBundleURLSchemes.0 "$info")" != nookbar ||
  "$(plist CFBundleURLTypes.0.CFBundleURLName "$info")" != com.lucasvu-labs.nookbar ]]; then
  echo "check-release-bundle: the Info.plist of $app does not register exactly the URL scheme nookbar" >&2
  failed=1
fi
if [[ "$(plist NSAppleScriptEnabled "$info")" != true || "$(plist OSAScriptingDefinition "$info")" != NookBar.sdef ]]; then
  echo "check-release-bundle: the Info.plist of $app does not turn on AppleScript with NookBar.sdef" >&2
  failed=1
fi
sdef="$app/Contents/Resources/NookBar.sdef"
if [[ ! -f "$sdef" ]] || ! xmllint --noout --dtdvalid /System/Library/DTDs/sdef.dtd "$sdef" 2>/dev/null; then
  echo "check-release-bundle: $app has no NookBar.sdef that its DTD accepts" >&2
  failed=1
else
  for command in 'toggle hidden zone' 'open quick search' 'list items' 'click item' 'switch profile'; do
    status=0
    grep -q "<command name=\"$command\"" "$sdef" || status=$?
    ((status <= 1)) || unreadable grep "$sdef"
    if ((status == 1)); then
      echo "check-release-bundle: NookBar.sdef of $app has no command $command" >&2
      failed=1
    fi
  done
fi
if [[ -f "$metadata" ]]; then
  actions="$(plist actions "$metadata")"
  entities="$(plist entities "$metadata")"
  for intent in ToggleHiddenItemsIntent ShowAllMenuBarItemsIntent OpenQuickSearchIntent SwitchMenuBarProfileIntent \
    ClickMenuBarItemIntent; do
    if ! grep -qx "$intent" <<<"$actions"; then
      echo "check-release-bundle: the App Intents metadata of $app names no $intent" >&2
      failed=1
    fi
  done
  for entity in ProfileEntity ItemEntity; do
    if ! grep -qx "$entity" <<<"$entities"; then
      echo "check-release-bundle: the App Intents metadata of $app names no $entity" >&2
      failed=1
    fi
  done
  shortcuts="$(plist autoShortcuts "$metadata")"
  if ((${shortcuts:-0} < 2)); then
    echo "check-release-bundle: the App Intents metadata of $app has fewer than two App Shortcuts" >&2
    failed=1
  fi
fi
((failed == 0)) || exit 1
echo "check-release-bundle: $files Mach-O files hold no Debug-only argument, only NookBarScanner calls AXUIElement," \
  "the App Intents metadata names the Focus filter, the automation intents and two App Shortcuts, the Location and" \
  "Apple Events entitlements and the usage descriptions are there, the URL scheme is nookbar, and AppleScript has a" \
  "valid NookBar.sdef"
