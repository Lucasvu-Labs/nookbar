#!/usr/bin/env bash
# Checks one NookBar.app before it goes into a GitHub release, as scripts/package-release.sh runs it on each build
# (SPEC-FURL-2026-11-30-001, ADR-FURL-2026-11-30-001):
#   - the app passes codesign --verify --deep --strict, and the app and NookBarScanner are signed ad hoc, with no team,
#     and carry the Hardened Runtime;
#   - the app's entitlements are among the three it has always had: the App Sandbox key set to false, Apple Events and
#     Location; NookBarScanner has none. So neither has get-task-allow, which Xcode adds to builds made outside an
#     archive (ADR-FURL-2026-11-13-002);
#   - the app and NookBarScanner hold exactly the architectures the file is named for: arm64, x86_64, or both for
#     universal;
#   - both carry the version asked for, and the app NookBar's bundle ID and LSMinimumSystemVersion 26.0.
# It names each thing it finds wrong, never an identity's name or a team ID, and exits 1; it exits 2 on a wrong argument
# and 0 otherwise, with one line that sums the build up.
#   scripts/check-dist-app.sh <NookBar.app> <X.Y.Z> <arm64|x86_64|universal>
set -euo pipefail

usage() {
  echo "usage: scripts/check-dist-app.sh <NookBar.app> <X.Y.Z> <arm64|x86_64|universal>" >&2
  exit 2
}
(($# == 3)) || usage
for tool in codesign lipo python3 /usr/libexec/PlistBuddy; do
  command -v "$tool" >/dev/null || {
    echo "check-dist-app: $tool is missing" >&2
    exit 2
  }
done
app="$1" version="$2" arch="$3"
[[ -d "$app/Contents/MacOS" && "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
case "$arch" in
  arm64 | x86_64) want="$arch" ;;
  universal) want="arm64 x86_64" ;;
  *) usage ;;
esac
service="$app/Contents/XPCServices/NookBarScanner.xpc"

problems=0
problem() {
  echo "check-dist-app: $arch: $*" >&2
  problems=$((problems + 1))
}
# has_line <text> <extended regex>: whether a line of the text matches. grep -c reads all of its input, so printf never
# writes into a closed pipe, which pipefail would count as a failure.
has_line() { printf '%s\n' "$1" | grep -cE -- "$2" >/dev/null; }
# words_in_order <words>: the words sorted, on one line.
words_in_order() { printf '%s\n' $1 | sort | tr '\n' ' ' | sed 's/ $//'; }
# entitlements <path>: one line per entitlement, its name, and =true or =false for a boolean; never another value,
# which could hold a team ID. The app always has the App Sandbox key, so a read that finds nothing fails below.
entitlements() {
  codesign --display --entitlements - --xml "$1" 2>/dev/null | python3 -I -c '
import plistlib, sys
data = sys.stdin.buffer.read()
start = data.find(b"<?xml")
start = start if start >= 0 else data.find(b"<plist")
for key, value in sorted((plistlib.loads(data[start:]) if start >= 0 else {}).items()):
    print(key + ("=true" if value is True else "=false" if value is False else ""))
'
}

[[ -d "$service" ]] || problem "the app holds no NookBarScanner.xpc"
codesign --verify --deep --strict "$app" 2>/dev/null || problem "codesign --verify --deep --strict fails"

for part in "app=$app" "NookBarScanner=$service"; do
  label="${part%%=*}" path="${part#*=}"
  [[ -d "$path" ]] || continue
  if ! info="$(codesign --display --verbose=2 "$path" 2>&1)"; then
    problem "$label is not signed"
    continue
  fi
  has_line "$info" '^Signature=adhoc$' || problem "$label is not signed ad hoc"
  if has_line "$info" '^TeamIdentifier=' && ! has_line "$info" '^TeamIdentifier=not set$'; then
    problem "$label is signed with a team"
  fi
  has_line "$info" '^CodeDirectory .*flags=0x[0-9a-f]+\([^)]*runtime' || problem "$label lacks the Hardened Runtime"

  granted="$(entitlements "$path")" || { problem "$label's entitlements cannot be read"; granted=""; }
  for entry in $granted; do
    case "$label=$entry" in
      app=com.apple.security.app-sandbox=false | app=com.apple.security.automation.apple-events* | \
        app=com.apple.security.personal-information.location*) ;;
      app=com.apple.security.app-sandbox=*) problem "the app turns the App Sandbox on" ;;
      *) problem "$label has the entitlement ${entry%%=*}" ;;
    esac
  done
  if [[ "$label" == app && " ${granted//$'\n'/ } " != *" com.apple.security.app-sandbox=false "* ]]; then
    problem "the app's entitlements lack the App Sandbox key set to false, or could not be read"
  fi

  if [[ "$label" == app ]]; then binary="$path/Contents/MacOS/NookBar"; else binary="$path/Contents/MacOS/NookBarScanner"; fi
  if archs="$(lipo -archs "$binary" 2>/dev/null)"; then
    [[ "$(words_in_order "$archs")" == "$(words_in_order "$want")" ]] || problem "$label holds $archs, not $want"
  else
    problem "$label's executable cannot be read by lipo"
  fi
  shown="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$path/Contents/Info.plist" 2>/dev/null || true)"
  [[ "$shown" == "$version" ]] || problem "$label carries version ${shown:-none}, not $version"
done

id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null || true)"
[[ "$id" == com.lucasvu-labs.nookbar ]] || problem "the app's bundle ID is ${id:-missing}"
minimum="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$app/Contents/Info.plist" 2>/dev/null || true)"
[[ "$minimum" == 26.0 ]] || problem "LSMinimumSystemVersion is ${minimum:-missing}, not 26.0"

if ((problems)); then
  echo "check-dist-app: $arch: $problems problem(s) in $app" >&2
  exit 1
fi
echo "check-dist-app: $arch $version: ad hoc with the Hardened Runtime and no team, allowed entitlements only, $want, macOS 26.0"
