#!/usr/bin/env bash
# make test-log-check: checks the log checks of make build, make test, make release, make test-one and make
# package-test. test-one and package-test fail when SwiftPM's log shows a test run that did not finish, or a filter that
# matched no test (SPEC-FURL-2026-11-16-004); all five fail on a Swift warning in this checkout's sources
# (SPEC-FURL-2026-11-18-009); a run without either still passes. Each case runs the real recipe through make, with a
# stand-in first on its PATH as swift and as xcodebuild, which notes its arguments, prints a saved log and exits as the
# case says, and a stand-in for mktemp that makes the recipe's temporary file in this check's own folder. DERIVED_DATA
# points into that folder too, so make release removes nothing of the checkout's own build. The saved logs follow what
# SwiftPM, xcodebuild and Swift Testing print. Nothing builds or opens. A case fails unless:
#   - make exits 0 for a pass, and otherwise names the recipe's own exit ("[test-one] Error 1"), since GNU make exits 2
#     for any failed recipe;
#   - the recipe's stop lines on stderr are the expected ones, in their order;
#   - the stand-in ran and got the recipe's whole command line, or did not run for test-one's usage line;
#   - make's output ends with the saved log as the stand-in printed it (make may print the recipe's command first),
#     but for test-one's usage line;
#   - the recipe left no temporary file behind, also when SIGINT, SIGTERM or SIGKILL stops it.
#   make test-log-check
set -euo pipefail
cd -P "$(dirname "$0")/.."
REPO="$PWD"

ROOT="$(mktemp -d "${TMPDIR:-/tmp}/nookbar-test-log-check.XXXXXX")"
ROOT="$(cd -P "$ROOT" && pwd)"
trap 'rm -rf "$ROOT"' EXIT
mkdir -p "$ROOT/logs" "$ROOT/tmp" "$ROOT/bin"
LOGS="$ROOT/logs"
failures=0

fail() {
  echo "test-log-check: FAIL: $*" >&2
  failures=$((failures + 1))
}
ok() { echo "test-log-check: ok: $*"; }

# The stand-in for swift and xcodebuild, first on the recipes' PATH: notes each argument on a line of its own, and
# which of descriptors 7 and 8, the recipe's log, it got; prints the saved log and exits as told; with STAND_IN_WAIT it
# then makes that file and waits, as a long build or test run does, until a signal ends it.
cat >"$ROOT/bin/swift" <<'EOF'
#!/bin/bash
for argument in "$@"; do printf '%s\n' "$argument"; done >"$STAND_IN_ARGS"
for fd in 7 8; do if { : >&"$fd"; } 2>/dev/null; then echo "$fd"; fi; done >"$STAND_IN_ARGS.fds"
cat "$STAND_IN_LOG"
if [[ -n "${STAND_IN_WAIT:-}" ]]; then touch "$STAND_IN_WAIT" && sleep 30; fi
exit "$STAND_IN_EXIT"
EOF
cp "$ROOT/bin/swift" "$ROOT/bin/xcodebuild"
# The recipes' mktemp: macOS's own puts a file in the user's temporary folder whatever TMPDIR says, so this one makes it
# in the check's own folder, where the check can see what a recipe leaves behind, and notes it.
cat >"$ROOT/bin/mktemp" <<EOF
#!/bin/bash
file="\$(/usr/bin/mktemp "$ROOT/tmp/tmp.XXXXXXXX")" && echo "\$file" >>"$ROOT/made" && echo "\$file"
EOF
chmod +x "$ROOT/bin/swift" "$ROOT/bin/xcodebuild" "$ROOT/bin/mktemp"

# The command lines the recipes give the tools, one argument per line.
SWIFT_ARGS=$'test\n--package-path\nNookBarKit\n--no-parallel'
filtered() { printf '%s\n--filter\n%s' "$SWIFT_ARGS" "$1"; }
XCODE_ARGS=$'-project\nNookBar.xcodeproj\n-scheme\nNookBar\n-derivedDataPath\n'"$ROOT/dd"
THIS_MAC=$'\n-destination\nplatform=macOS,arch='"$(uname -m)"
BUILD_ARGS="$XCODE_ARGS$THIS_MAC"$'\n-configuration\nDebug\nbuild'
TEST_ARGS="$XCODE_ARGS$THIS_MAC"$'\ntest'
RELEASE_ARGS="$XCODE_ARGS"$'\n-destination\ngeneric/platform=macOS\n-configuration\nRelease\nbuild'

# The saved logs. Each test target's run starts with "Test run started." and ends with its "Test run with" summary,
# whether its tests pass or fail; a run of every test starts with XCTest's empty "All tests" blocks, one per target.
build() { printf 'Building for debugging...\nBuild complete! (0.41 sec)\n'; }
run_started() {
  printf '◇ Test run started.\n↳ Testing Library Version: 2084\n↳ Target Platform: arm64e-apple-macos14.0\n'
}
xctest() {
  local target
  for target in 1 2 3; do
    printf "Test Suite 'All tests' started at 2026-11-16 22:51:27.545.\n"
    printf "Test Suite 'All tests' passed at 2026-11-16 22:51:27.547.\n"
    printf '\t Executed 0 tests, with 0 failures (0 unexpected) in 0.000 (0.001) seconds\n'
  done
}
# Ends as the test process did when a parameterized test's case called exit(0): no line follows.
exit_probe_cut() {
  run_started
  cat <<'EOF'
◇ Suite "Exit probe" started.
◇ Test "a passes" started.
✔ Test "a passes" passed after 0.001 seconds.
◇ Test "b ends the test process with exit 0" started.
◇ Test case passing 1 argument code → 0 to "b ends the test process with exit 0" started.
EOF
}
exit_probe_full() {
  run_started
  cat <<'EOF'
◇ Suite "Exit probe" started.
◇ Test "a passes" started.
✔ Test "a passes" passed after 0.001 seconds.
◇ Test "b ends the test process with exit 0" started.
◇ Test case passing 1 argument code → 0 to "b ends the test process with exit 0" started.
✔ Test "b ends the test process with exit 0" passed after 0.001 seconds.
✔ Suite "Exit probe" passed after 0.002 seconds.
✔ Test run with 2 tests in 1 suite passed after 0.002 seconds.
EOF
}
later_probe() {
  run_started
  cat <<'EOF'
◇ Suite "Later probe" started.
◇ Test "one passes" started.
✔ Test "one passes" passed after 0.001 seconds.
✔ Suite "Later probe" passed after 0.001 seconds.
✔ Test run with 1 test in 1 suite passed after 0.001 seconds.
EOF
}
panel_probe() {
  run_started
  cat <<'EOF'
◇ Suite "Panel probe" started.
◇ Test "a closes a shown panel through performClose" started.
✔ Test "a closes a shown panel through performClose" passed after 0.075 seconds.
◇ Test "b shows and hides another panel" started.
✔ Test "b shows and hides another panel" passed after 0.008 seconds.
◇ Test "c shows and hides a third panel" started.
✔ Test "c shows and hides a third panel" passed after 0.006 seconds.
✔ Suite "Panel probe" passed after 0.091 seconds.
✔ Test run with 3 tests in 1 suite passed after 0.091 seconds.
EOF
}
# Swift Testing's SF Symbols (SWT_SF_SYMBOLS_ENABLED) in terminal colours, for a test with no display name.
ESC=$'\033'
SYMBOL=$'\xf4\x80\x9f\x88'
coloured() { printf '%s[1;90m%s%s[0m %s\n' "$ESC" "$SYMBOL" "$ESC" "$1"; }
colour_probe_cut() {
  coloured 'Test run started.'
  coloured 'Test aPasses() started.'
}
# Swift warnings as the compiler prints them: at the start of a line, with the file's absolute path. SwiftPM adds an
# excerpt under each, whose own "warning:" has no path, and xcodebuild starts with its command and ends with a verdict.
SOURCE_FILE=NookBarKit/Sources/NookBarPlatform/RuleEnvironmentSources.swift
SOURCE_WARNING="55:13: call to main actor-isolated static method 'isDark' in a synchronous nonisolated context \
[#ActorIsolatedCall]"
APP_FILE=NookBar/AppDelegate.swift
APP_WARNING="12:9: initialization of immutable value 'unused' was never used; consider replacing with assignment \
to '_' or removing it"
TEST_FILE=NookBarKit/Tests/NookBarCoreTests/CopyElectionTests.swift
TEST_WARNING="20:13: variable 'first' was never mutated; consider changing to 'let' constant"
# warning <file> <line:column: message>: the compiler's line, with the excerpt SwiftPM prints under it.
warning() {
  printf '%s:%s\n' "$1" "${2/: /: warning: }"
  printf '   |             `- warning: %s\n' "${2#*: }"
}
# warned <target> <file> <line:column: message>: the line the recipe prints for it.
warned() { printf '%s: Swift warning in this checkout: %s:%s' "$1" "$2" "$3"; }
xcode_start() {
  cat <<'EOF'
Command line invocation:
    /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild -project NookBar.xcodeproj -scheme NookBar build

SwiftCompile normal arm64 Compiling AppDelegate.swift (in target 'NookBar' from project 'NookBar')
EOF
}
succeeded() { printf '** BUILD SUCCEEDED **\n'; }
ln -s "$REPO" "$ROOT/checkout-link"

{ build && exit_probe_full && later_probe; } >"$LOGS/two-runs.log"
{ build && exit_probe_cut && later_probe; } >"$LOGS/first-run-cut.log"
{ build && run_started && printf '◇ Suite "Test helpers" started.\n'; } >"$LOGS/cut-before-tests.log"
colour_probe_cut >"$LOGS/colour-cut.log"
{ cat "$LOGS/colour-cut.log" && coloured 'Test aPasses() passed after 0.001 seconds.' &&
  coloured 'Test run with 1 test passed after 0.001 seconds.'; } >"$LOGS/colour-full.log"
{ build && run_started && cat <<'EOF'; } >"$LOGS/failed-run.log"
◇ Suite "Exit probe" started.
◇ Test "a passes" started.
✘ Test "a passes" recorded an issue at ExitTests.swift:7:5: Expectation failed: ProbeKit.value == 2
✘ Test "a passes" failed after 0.026 seconds with 1 issue.
◇ Test "c never runs" started.
✔ Test "c never runs" passed after 0.001 seconds.
✘ Suite "Exit probe" failed after 0.026 seconds with 1 issue.
✘ Test run with 2 tests in 1 suite failed after 0.026 seconds with 1 issue.
Note: Some test targets reported failures:
  - ProbeExitTests (Swift Testing)
EOF
{ build && printf 'warning: No matching test cases were run\n'; } >"$LOGS/no-match.log"
build >"$LOGS/build-only.log"
printf 'Building for debugging...\nerror: emit-module command failed with exit code 1\n' >"$LOGS/build-failed.log"
{ build && xctest && panel_probe && later_probe && exit_probe_full; } >"$LOGS/every-test.log"
{ build && xctest && panel_probe && later_probe && exit_probe_cut; } >"$LOGS/every-test-last-cut.log"
{ build && warning "$REPO/$SOURCE_FILE" "$SOURCE_WARNING" && exit_probe_full; } >"$LOGS/source-warning.log"
{ build && warning "$REPO/$TEST_FILE" "$TEST_WARNING" && xctest && later_probe; } >"$LOGS/test-warning.log"
{ build && warning "$REPO/$SOURCE_FILE" "$SOURCE_WARNING" && exit_probe_cut; } >"$LOGS/cut-and-warning.log"
{ xcode_start && warning "$REPO/$APP_FILE" "$APP_WARNING" && succeeded; } >"$LOGS/app-warning.log"
{ xcode_start && warning "$REPO/$APP_FILE" "$APP_WARNING" && warning "$REPO/$APP_FILE" "$APP_WARNING" &&
  succeeded; } >"$LOGS/app-warning-twice.log"
{ xcode_start && printf '%s\n' "$REPO/$APP_FILE:12:9: error: cannot find 'unused' in scope" \
  '** BUILD FAILED **'; } >"$LOGS/xcode-failed.log"
{ xcode_start && warning "$REPO/$APP_FILE" "$APP_WARNING" && printf '** BUILD FAILED **\n'; } \
  >"$LOGS/xcode-failed-warning.log"
{ xcode_start && warning "$ROOT/checkout-link/$APP_FILE" "$APP_WARNING" && succeeded; } >"$LOGS/linked-warning.log"
{ xcode_start && warning "$ROOT/checkout-link/$APP_FILE" "$APP_WARNING" && warning "$REPO/$APP_FILE" "$APP_WARNING" &&
  succeeded; } >"$LOGS/linked-and-real.log"
# Lines that say warning but are no Swift warning in this checkout's sources: Xcode's own line on every build, a file
# of the SDK, and files generated into the checkout's build output by Xcode and by SwiftPM.
APP_INTENTS="2026-11-18 20:17:23.207 appintentsmetadataprocessor[4385:51444457] warning: Metadata extraction skipped, \
no AppIntents.framework dependency found"
SDK_FILE=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/Overlay.swift
XCODE_GENERATED="$REPO/build/DerivedData/Build/Intermediates.noindex/NookBar.build/Debug/NookBar.build/DerivedSources\
/GeneratedAssetSymbols.swift"
SWIFTPM_GENERATED="$REPO/NookBarKit/.build/arm64-apple-macosx/debug/NookBarUI.build/DerivedSources\
/resource_bundle_accessor.swift"
{ xcode_start && printf '%s\n' "$APP_INTENTS" && warning "$SDK_FILE" "3:1: a warning in a file of Xcode's SDK" &&
  warning "$XCODE_GENERATED" "9:5: a warning in the generated asset symbols" &&
  warning "$SWIFTPM_GENERATED" "4:1: a warning in SwiftPM's generated accessor" && succeeded; } >"$LOGS/not-ours.log"

# run <target> <log> <stand-in exit> [make arguments...]: runs the recipe as its own make, whatever make runs this
# script, and leaves make's exit in code, its output in out and err, and the stand-in's arguments in args.
run() {
  local target="$1" log="$2" status="$3"
  shift 3
  rm -f "$ROOT/args" "$ROOT/args.fds" "$ROOT/out" "$ROOT/err"
  code=0
  env -u MAKEFLAGS -u MFLAGS -u MAKELEVEL -u BUILD_FLAGS \
    STAND_IN_LOG="$log" STAND_IN_EXIT="$status" STAND_IN_ARGS="$ROOT/args" PATH="$ROOT/bin:$PATH" \
    make --no-print-directory -C "$REPO" "$target" DERIVED_DATA="$ROOT/dd" "$@" >"$ROOT/out" 2>"$ROOT/err" ||
    code=$?
}

# expect <case> <target> <log> <recipe exit> <stop lines> <arguments, one per line, or - when it must not run>
expect() {
  local name="$1" target="$2" log="$3" recipe="$4" stops="$5" arguments="$6" before=$failures printed size
  if [[ "$recipe" == 0 ]]; then
    [[ "$code" == 0 ]] || fail "$name: make exited $code"
  elif ! grep -Eq "\[(Makefile:[0-9]+: )?$target\] Error $recipe\$" "$ROOT/err"; then
    fail "$name: the recipe did not end with exit $recipe (make exited $code)"
  fi
  printed="$(grep -v '^make.*: \*\*\* ' "$ROOT/err" || true)"
  [[ "$printed" == "$stops" ]] || fail "$name: the recipe printed [$printed], not [$stops]"
  if [[ "$arguments" == - ]]; then
    [[ ! -e "$ROOT/args" ]] || fail "$name: the tool ran"
  elif [[ ! -e "$ROOT/args" ]]; then
    fail "$name: the tool did not run"
  else
    [[ "$(cat "$ROOT/args")" == "$arguments" ]] ||
      fail "$name: the tool got [$(tr '\n' ' ' <"$ROOT/args" 2>/dev/null)], not [$(tr '\n' ' ' <<<"$arguments")]"
    # A tool that kept the log's descriptors would pass them to a daemon that outlives it, keeping the log alive.
    [[ ! -s "$ROOT/args.fds" ]] || fail "$name: the tool got the log's descriptors $(tr '\n' ' ' <"$ROOT/args.fds")"
    # The log comes out whole as it ran; make may print the recipe's command line before it.
    size="$(wc -c <"$log")"
    tail -c "$size" "$ROOT/out" | cmp -s - "$log" || fail "$name: make did not print the log as the tool did"
  fi
  [[ -z "$(ls -A "$ROOT/tmp")" ]] || fail "$name: the recipe left $(ls -A "$ROOT/tmp" | tr '\n' ' ')behind"
  rm -rf "$ROOT/tmp" && mkdir "$ROOT/tmp"
  [[ "$failures" -ne "$before" ]] || ok "$name"
}

NO_SUMMARY='a test run has no "Test run with" summary: its test process ended'
LEFT='and the tests after it did not run'
CUT_PROBE="after test \"b ends the test process with exit 0\" started, $LEFT"

# SPEC-FURL-2026-11-16-004: test runs that did not finish, and filters that matched nothing.
run test-one "$LOGS/two-runs.log" 0 FILTER=Probe
expect "R1.c two runs, each with its summary, pass" test-one "$LOGS/two-runs.log" 0 "" "$(filtered Probe)"

run test-one "$LOGS/first-run-cut.log" 0 FILTER=Probe
expect "R1.a a run cut after a test started fails and names that test" test-one "$LOGS/first-run-cut.log" 1 \
  "test-one: $NO_SUMMARY $CUT_PROBE" "$(filtered Probe)"

run test-one "$LOGS/cut-before-tests.log" 0 FILTER=Probe
expect "R1.b a run cut before its first test fails, though its suite's name starts with Test" test-one \
  "$LOGS/cut-before-tests.log" 1 \
  "test-one: $NO_SUMMARY before any test started" "$(filtered Probe)"

run test-one "$LOGS/colour-full.log" 0 FILTER=aPasses
expect "R3.a a finished run in SF Symbols and colours passes" test-one "$LOGS/colour-full.log" 0 "" \
  "$(filtered aPasses)"

run test-one "$LOGS/colour-cut.log" 0 FILTER=aPasses
expect "R3.b the same run cut after aPasses() fails and names it" test-one "$LOGS/colour-cut.log" 1 \
  "test-one: $NO_SUMMARY after test aPasses() started, $LEFT" "$(filtered aPasses)"

run test-one "$LOGS/failed-run.log" 1 FILTER=Probe
expect "R3.c a failed run with its summary fails through SwiftPM's exit alone" test-one "$LOGS/failed-run.log" 1 \
  "" "$(filtered Probe)"

run test-one "$LOGS/no-match.log" 0 'FILTER=ZoneLayoutTests|ZoneTests'
expect "R4.a a filter with | reaches swift test whole, and matching nothing fails" test-one "$LOGS/no-match.log" 1 \
  "test-one: no test matches ZoneLayoutTests|ZoneTests" "$(filtered 'ZoneLayoutTests|ZoneTests')"

run test-one "$LOGS/two-runs.log" 0 FILTER=
expect "U1 no FILTER prints the usage and runs nothing" test-one "$LOGS/two-runs.log" 2 "" -
[[ "$(cat "$ROOT/out")" == "usage: make test-one FILTER=CopyElection" ]] ||
  fail "U1 no FILTER printed [$(cat "$ROOT/out")]"

run package-test "$LOGS/every-test.log" 0
expect "R2.b a run of every test, each target with its summary, passes" package-test "$LOGS/every-test.log" 0 "" \
  "$SWIFT_ARGS"

run package-test "$LOGS/every-test-last-cut.log" 0
expect "R2.a a run of every test whose last target was cut fails and names the test" package-test \
  "$LOGS/every-test-last-cut.log" 1 "package-test: $NO_SUMMARY $CUT_PROBE" "$SWIFT_ARGS"

run package-test "$LOGS/every-test.log" 1
expect "INV1 a finished run fails when swift test exits 1" package-test "$LOGS/every-test.log" 1 "" "$SWIFT_ARGS"

run test-one "$LOGS/build-only.log" 0 FILTER=Probe
expect "R7.a no run at all fails though swift test exited 0" test-one "$LOGS/build-only.log" 1 \
  "test-one: no test run started, though swift test exited 0" "$(filtered Probe)"

run package-test "$LOGS/build-failed.log" 1
expect "R7.b a failed build fails through SwiftPM's exit alone" package-test "$LOGS/build-failed.log" 1 "" \
  "$SWIFT_ARGS"

# SPEC-FURL-2026-11-18-009: Swift warnings in this checkout's sources.
run test-one "$LOGS/source-warning.log" 0 FILTER=Probe
expect "warnings R1.a a warning in NookBarKit's sources fails test-one" test-one "$LOGS/source-warning.log" 1 \
  "$(warned test-one "$SOURCE_FILE" "$SOURCE_WARNING")" "$(filtered Probe)"

run package-test "$LOGS/test-warning.log" 0
expect "warnings R1.c a warning in a test file fails package-test" package-test "$LOGS/test-warning.log" 1 \
  "$(warned package-test "$TEST_FILE" "$TEST_WARNING")" "$SWIFT_ARGS"

for case in "build:$BUILD_ARGS" "test:$TEST_ARGS" "release:$RELEASE_ARGS"; do
  target="${case%%:*}"
  run "$target" "$LOGS/app-warning.log" 0
  expect "warnings R1.b a warning in the app's sources fails $target" "$target" "$LOGS/app-warning.log" 1 \
    "$(warned "$target" "$APP_FILE" "$APP_WARNING")" "${case#*:}"
done

run release "$LOGS/app-warning-twice.log" 0
expect "warnings R1.d the same warning twice, as a build for two architectures prints it, comes out once" release \
  "$LOGS/app-warning-twice.log" 1 "$(warned release "$APP_FILE" "$APP_WARNING")" "$RELEASE_ARGS"

run build "$LOGS/app-warning.log" 0 BUILD_FLAGS=-quiet
expect "warnings R1.e make watch's quiet build fails on a warning" build "$LOGS/app-warning.log" 1 \
  "$(warned build "$APP_FILE" "$APP_WARNING")" "$BUILD_ARGS"$'\n-quiet'

run build "$LOGS/linked-and-real.log" 0
expect "warnings R1 one warning through a link and through the real path comes out once" build \
  "$LOGS/linked-and-real.log" 1 "$(warned build "$APP_FILE" "$APP_WARNING")" "$BUILD_ARGS"

run build "$LOGS/not-ours.log" 0
expect "warnings R2.a Xcode's AppIntents line, the SDK, build output and excerpts pass" build "$LOGS/not-ours.log" 0 \
  "" "$BUILD_ARGS"

run build "$LOGS/linked-warning.log" 0
expect "warnings R3.a a warning through a link to the checkout fails" build "$LOGS/linked-warning.log" 1 \
  "$(warned build "$APP_FILE" "$APP_WARNING")" "$BUILD_ARGS"

run test-one "$LOGS/cut-and-warning.log" 0 FILTER=Probe
expect "warnings R4.a a cut run and a warning both come out, the run first" test-one "$LOGS/cut-and-warning.log" 1 \
  "test-one: $NO_SUMMARY $CUT_PROBE"$'\n'"$(warned test-one "$SOURCE_FILE" "$SOURCE_WARNING")" "$(filtered Probe)"

# INV1 and U2 for xcodebuild's targets: its own failure keeps its exit, and an error line is no warning; a failed build
# still names its warning, and then the recipe exits 1.
for case in "build:$BUILD_ARGS" "test:$TEST_ARGS" "release:$RELEASE_ARGS"; do
  target="${case%%:*}"
  run "$target" "$LOGS/xcode-failed.log" 65
  expect "warnings INV1 $target fails with xcodebuild's own exit 65" "$target" "$LOGS/xcode-failed.log" 65 "" \
    "${case#*:}"
done
run build "$LOGS/xcode-failed-warning.log" 65
expect "warnings INV1 a failed build still names its warning, and the recipe exits 1" build \
  "$LOGS/xcode-failed-warning.log" 1 "$(warned build "$APP_FILE" "$APP_WARNING")" "$BUILD_ARGS"

# interrupt <target> <signal>: starts the recipe in a process group of its own, with a stand-in that prints a log and
# waits; once the recipe has made its temporary file, sends the signal to the whole group, as Ctrl-C, a kill of the
# group or kill -9 does, and checks that make fails and no temporary file is left.
interrupt() {
  local target="$1" signal="$2" name="U3 $1 stopped by SIG$2 leaves no temporary file" pid before=$failures
  rm -f "$ROOT/args" "$ROOT/waiting" "$ROOT/made"
  env -u MAKEFLAGS -u MFLAGS -u MAKELEVEL -u BUILD_FLAGS \
    STAND_IN_LOG="$LOGS/two-runs.log" STAND_IN_EXIT=0 STAND_IN_ARGS="$ROOT/args" STAND_IN_WAIT="$ROOT/waiting" \
    PATH="$ROOT/bin:$PATH" python3 -I -c 'import os, sys; os.setpgrp(); os.execvp(sys.argv[1], sys.argv[1:])' \
    make --no-print-directory -C "$REPO" "$target" DERIVED_DATA="$ROOT/dd" FILTER=Probe \
    >"$ROOT/out" 2>"$ROOT/err" &
  pid=$!
  for _ in $(seq 50); do
    [[ -e "$ROOT/waiting" ]] && break
    sleep 0.1
  done
  if [[ ! -e "$ROOT/waiting" || ! -s "$ROOT/made" ]]; then
    fail "$name: the recipe never reached its run with its temporary file"
  fi
  kill "-$signal" -- "-$pid" 2>/dev/null || true
  code=0
  { wait "$pid"; } 2>/dev/null || code=$?
  [[ "$code" != 0 ]] || fail "$name: make exited 0"
  [[ -z "$(ls -A "$ROOT/tmp")" ]] || fail "$name: the recipe left $(ls -A "$ROOT/tmp" | tr '\n' ' ')behind"
  rm -rf "$ROOT/tmp" && mkdir "$ROOT/tmp"
  [[ "$failures" -ne "$before" ]] || ok "$name"
}

for signal in INT TERM KILL; do
  for target in test-one package-test build test release; do
    interrupt "$target" "$signal"
  done
done

if [[ "$failures" -gt 0 ]]; then
  echo "test-log-check: $failures problem(s)" >&2
  exit 1
fi
echo "test-log-check: every case passed"
