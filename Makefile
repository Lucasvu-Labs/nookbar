# Terminal and CI shortcuts around xcodebuild. NookBar.xcodeproj is the source of truth: open it in Xcode for day-to-day
# work, and change targets, capabilities and signing there (ADR-FURL-2026-11-13-002).
# macOS ships GNU Make 3.81, which has no .SHELLFLAGS: every recipe checks its own errors with && and exit.
SHELL := /bin/bash

# xcode-select may point at the Command Line Tools, which have no xcodebuild: use Xcode when it is installed.
ifneq (,$(wildcard /Applications/Xcode.app/Contents/Developer))
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
endif

PROJECT := NookBar.xcodeproj
SCHEME := NookBar
DERIVED_DATA := build/DerivedData
# The arch keeps xcodebuild from picking a Rosetta destination on Apple silicon.
DESTINATION := platform=macOS,arch=$(shell uname -m)
XCODEBUILD := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -derivedDataPath $(DERIVED_DATA)
# SwiftPM runs Swift Testing's tests in parallel, the NookBar scheme one at a time (parallelizable NO). NookBarUI's tests
# share the main actor, and a timing test such as DisplayLinkTickerTests needs the main queue free while it counts
# ticks, so every SwiftPM run here goes one test at a time, as the scheme does.
SWIFT_TEST := swift test --package-path NookBarKit --no-parallel
BUILD_FLAGS ?=
SOURCES := NookBar NookBarScanner NookBarKit
INTERMEDIATES := $(DERIVED_DATA)/Build/Intermediates.noindex

APP_ID := com.lucasvu-labs.nookbar
CONFIG ?= Debug
APP := $(DERIVED_DATA)/Build/Products/$(CONFIG)/NookBar.app
SERVICE := $(APP)/Contents/XPCServices/NookBarScanner.xpc
DEBUG_APP := $(DERIVED_DATA)/Build/Products/Debug/NookBar.app
DATA_DIR := $(HOME)/Library/Application Support/$(APP_ID)
LOG_PREDICATE := subsystem == "$(APP_ID)"
LAST ?= 30m
AGK ?= $(HOME)/.agent-kit/bin/agk
# The Xcode CI runs, which this Mac must build with too (ADR-FURL-2026-11-23-001).
XCODE_VERSION = $(shell cat .xcode-version)

.PHONY: help build release dist run run-fresh kill watch smoke snapshots measure probes probe-grants lock-check test package-test \
	test-one test-log-check launch-reading-check release-scripts-check \
	coverage xcode-check lint format \
	strings strings-in-sync strings-check ai-config-check check logs logs-recent sign-check bundle-tree \
	reset-permissions reset-data clean

help:
	@echo "Build and check"
	@echo "  make build              Debug build of NookBar.app with NookBarScanner (Config/Signing.xcconfig signs it)"
	@echo "  make release            Release build: universal, Hardened Runtime, signed as Debug is (Config/Signing.xcconfig)"
	@echo "  make dist               GitHub release files from this checkout, ad hoc: DMG and zip for arm64, x86_64 and"
	@echo "                          universal with SHA256SUMS.txt, in build/dist (VERSION=X.Y.Z checks the version)"
	@echo "  make test               NookBarKit tests through the NookBar scheme, as CI runs them"
	@echo "  make xcode-check        Check that Xcode is the version .xcode-version names, the one CI runs; lint and test"
	@echo "                          run it first"
	@echo "  make package-test       The same tests with SwiftPM alone, one at a time as the scheme runs them"
	@echo "  make test-one FILTER=x  Only the NookBarKit tests whose name matches x"
	@echo "  make test-log-check     The log checks of build, test, release, test-one and package-test, on saved logs"
	@echo "  make release-scripts-check  The release notes, the publishing step with a stand-in for gh, the Release"
	@echo "                          workflow and the README's file names (CASES=notes publish workflow readme)"
	@echo "  make coverage           NookBarKit tests with a coverage report per file"
	@echo "  make lint | format      swift-format: strict lint, or format in place"
	@echo "  make strings            Add the interface strings of the last build to the String Catalogs"
	@echo "  make strings-in-sync    Check that the String Catalogs hold every string in the code"
	@echo "  make strings-check      strings-in-sync, then check that every entry has a reviewed Vietnamese translation"
	@echo "  make ai-config-check    The agent configuration: .claude, .agents, .mcp.json, references, agk check"
	@echo "  make check              lint, test, strings-check and ai-config-check: what to pass before a commit"
	@echo "Run and debug"
	@echo "  make run                Debug build, then open it"
	@echo "  make run-fresh          Quit the Debug build and open it again; LANG=vi|en picks the language for this start,"
	@echo "                          SECOND=1 starts it next to another copy (otherwise that copy opens its Settings)"
	@echo "  make kill               Quit the Debug build (never another copy of NookBar)"
	@echo "  make watch              Build and reopen the Debug build each time a source file is saved"
	@echo "  make smoke              Open the Debug build and check its agent, single-copy, XPC, restart and quit behaviour"
	@echo "  make snapshots          Draw the Settings window and list the menus in English and Vietnamese (build/snapshots)"
	@echo "  make measure            Measure a Release build's memory, CPU, wakeups and launch time against the budgets"
	@echo "  make probes             Measure the S0 gates on this Mac (PROBE=G1,G2; needs the grants and conflicting menu bar managers quit)"
	@echo "  make probe-grants       The owner's: ask macOS for Accessibility and Screen Recording for the Debug build"
	@echo "  make lock-check         The run lock that lets one of smoke, snapshots, measure and probes run at a time,"
	@echo "                          checked with stand-ins on copies of the scripts (nothing opens)"
	@echo "  make launch-reading-check  The launch reading that smoke takes, on saved log lines (nothing opens)"
	@echo "  make logs | logs-recent Stream NookBar's logs, or show the last 30 minutes (LAST=2h for more)"
	@echo "  make sign-check         What kind of identity signed the app and NookBarScanner, and how (CONFIG=Release)"
	@echo "  make bundle-tree        What the app bundle contains (CONFIG=Release)"
	@echo "Reset (the owner runs these)"
	@echo "  make reset-permissions  Forget NookBar's privacy permissions"
	@echo "  make reset-data         Move NookBar's data folder and defaults to the Trash"
	@echo "  make clean              Remove build/ and NookBarKit/.build"

# build, test, release, test-one and package-test show their tool's output as it comes and keep it in a log that loses
# its name as soon as it is open for writing (7) and reading (8), so macOS frees it however the recipe ends, Ctrl-C and
# kill -9 included; an EXIT trap would not do, since bash 3.2 often skips it on SIGTERM. The tool itself does not get
# 7 and 8, so a daemon it leaves running cannot keep the log alive (measure.sh closes its fd 9 for the same reason).
# Checks then read the log through /dev/fd/8 and fail the recipe with exit 1; otherwise it exits as its tool did. All
# five fail on a Swift warning in this checkout's sources: .treatAllWarnings(as: .error) and
# SWIFT_TREAT_WARNINGS_AS_ERRORS let some through, such as #ActorIsolatedCall (scripts/check_build_warnings.py,
# SPEC-FURL-2026-11-18-009). A build that does not recompile a file prints none of its warnings. Run make
# test-log-check after changing these recipes or the scripts.
LOG_OPEN = log="$$(mktemp)"; exec 7>"$$log" 8<"$$log"; rm -f "$$log";
LOG_KEEP = 7>&- 8<&- 2>&1 | tee /dev/fd/7; status=$${PIPESTATUS[0]};
LOG_WARNINGS = python3 -I scripts/check_build_warnings.py $@ "$(CURDIR)" /dev/fd/8 || status=1;

build:
	@$(LOG_OPEN) $(XCODEBUILD) -destination '$(DESTINATION)' -configuration Debug build $(BUILD_FLAGS) $(LOG_KEEP) \
		$(LOG_WARNINGS) exit $$status

# Universal (arm64 and x86_64), Hardened Runtime on, signed through Config/Signing.xcconfig as Debug is: with the
# Apple Development identity Config/Local.xcconfig names, or ad hoc without one. Xcode decides whether to copy
# NookBarScanner into the app from its state when the build starts, so after the identity changes the first Release
# build would seal the copy signed the old way (Debug copies it in every build). Removing the copy makes every Release
# build copy it, then sign the app again (ADR-FURL-2026-11-13-002).
release:
	rm -rf "$(DERIVED_DATA)/Build/Products/Release/NookBar.app/Contents/XPCServices"
	@$(LOG_OPEN) $(XCODEBUILD) -destination 'generic/platform=macOS' -configuration Release build $(LOG_KEEP) \
		$(LOG_WARNINGS) exit $$status

# The files of a GitHub release, built from this checkout as the Release workflow builds a tag: one Release archive for
# each of arm64, x86_64 and both, signed ad hoc whatever Config/Local.xcconfig names, each checked and packed as
# NookBar_X.Y.Z_<arch>.dmg and .zip, with SHA256SUMS.txt, in build/dist. VERSION=X.Y.Z fails the run when the app
# carries another version (SPEC-FURL-2026-11-30-001, ADR-FURL-2026-11-30-001).
dist: xcode-check
	rm -rf build/dist
	scripts/package-release.sh --source . --out build/dist $(if $(VERSION),--version $(VERSION))

test: xcode-check
	@$(LOG_OPEN) $(XCODEBUILD) -destination '$(DESTINATION)' test $(LOG_KEEP) $(LOG_WARNINGS) exit $$status

# SwiftPM exits 0 when FILTER matches no test, so a typo would pass, and when a test process ends early with exit 0,
# so the tests after it would pass without running. scripts/check_test_log.py reads the log before the warnings check:
# test-one fails on SwiftPM's warning, and both fail on a test run without its "Test run with" summary, naming the test
# that started last (SPEC-FURL-2026-11-16-004). xcodebuild, and so make test, fails such a run by itself.
package-test:
	@$(LOG_OPEN) $(SWIFT_TEST) $(LOG_KEEP) \
		python3 -I scripts/check_test_log.py $@ "$$status" /dev/fd/8 || status=1; $(LOG_WARNINGS) exit $$status

test-one:
	@test -n "$(FILTER)" || { echo "usage: make test-one FILTER=CopyElection"; exit 2; }
	@$(LOG_OPEN) $(SWIFT_TEST) --filter "$(FILTER)" $(LOG_KEEP) \
		python3 -I scripts/check_test_log.py $@ "$$status" /dev/fd/8 "$(FILTER)" || status=1; \
		$(LOG_WARNINGS) exit $$status

# SwiftPM builds one test bundle per test target; the report merges them.
coverage:
	$(SWIFT_TEST) --enable-code-coverage
	@bin="$$(swift build --package-path NookBarKit --show-bin-path)"; objects=""; \
	for bundle in "$$bin"/*Tests.xctest; do objects="$$objects -object $$bundle/Contents/MacOS/$$(basename $$bundle .xctest)"; done; \
	xcrun llvm-cov report $$objects -instr-profile "$$bin/codecov/default.profdata" \
		-ignore-filename-regex '(/Tests/|/\.build/)' -show-region-summary=false -show-branch-summary=false

# CI runs the Xcode that .xcode-version names, the one this Mac builds with (ADR-FURL-2026-11-23-001): lint and test,
# whose results depend on swift-format, the compiler and the SDK, stop first when the Xcode here is another one. The full
# path keeps the stand-in xcodebuild that make test-log-check puts on PATH from answering for the real one.
xcode-check:
	@found="$$("$(DEVELOPER_DIR)/usr/bin/xcodebuild" -version 2>/dev/null | sed -n '1s/^Xcode //p')"; \
	if [[ -z "$$found" || "$$found" != "$(XCODE_VERSION)" ]]; then \
		echo "CI runs Xcode $(XCODE_VERSION), the version .xcode-version names, but $(DEVELOPER_DIR) holds Xcode" \
			"$${found:-none}: select Xcode $(XCODE_VERSION), or change .xcode-version and CI's runner together" \
			"(ADR-FURL-2026-11-23-001)." >&2; \
		exit 1; \
	fi; \
	echo "Xcode $$found, the version CI runs."

lint: xcode-check
	xcrun swift-format lint --strict --recursive --parallel $(SOURCES)

format:
	xcrun swift-format format --in-place --recursive --parallel $(SOURCES)

# Xcode adds new strings to the catalogs when you build in the IDE; a command line build only extracts them
# (ADR-WS-2026-10-22-004). Translate the new keys after make strings; StringCatalogTests fails until they are reviewed.
UI_CATALOG := NookBarKit/Sources/NookBarUI/Resources/Localizable.xcstrings
APP_CATALOG := NookBar/Localizable.xcstrings
UI_STRINGS = $$(find $(INTERMEDIATES)/NookBarKit.build/Debug/NookBarUI-t.build -name '*.stringsdata')
APP_STRINGS = $$(find $(INTERMEDIATES)/NookBar.build/Debug/NookBar.build -name '*.stringsdata')
CATALOG_COPIES := build/strings-check

strings: build
	xcrun xcstringstool sync $(UI_CATALOG) --stringsdata $(UI_STRINGS)
	xcrun xcstringstool sync $(APP_CATALOG) --stringsdata $(APP_STRINGS)

# Syncing copies of the catalogs, named as the originals since the name is the table, changes nothing when every
# string in the code is in a catalog. CI runs it after make test.
strings-in-sync: build
	@mkdir -p $(CATALOG_COPIES)/ui $(CATALOG_COPIES)/app
	@cp $(UI_CATALOG) $(CATALOG_COPIES)/ui/ && cp $(APP_CATALOG) $(CATALOG_COPIES)/app/
	@xcrun xcstringstool sync $(CATALOG_COPIES)/ui/Localizable.xcstrings --stringsdata $(UI_STRINGS)
	@xcrun xcstringstool sync $(CATALOG_COPIES)/app/Localizable.xcstrings --stringsdata $(APP_STRINGS)
	@cmp -s $(CATALOG_COPIES)/ui/Localizable.xcstrings $(UI_CATALOG) \
		&& cmp -s $(CATALOG_COPIES)/app/Localizable.xcstrings $(APP_CATALOG) \
		|| { echo "The String Catalogs do not match the code: run make strings, then translate the new keys."; exit 1; }
	@echo "The String Catalogs match the code."

strings-check: strings-in-sync
	swift test --package-path NookBarKit --filter StringCatalogTests

# The agent kit's own check runs where the kit is installed; CI has no kit and checks the repository's part only.
# scripts/check_decisions.py fails as decision-log --strict does, except on the WS and KIT references that a clone or
# worktree away from ../../lucasvu-labs and ../../agent-kit cannot read.
ai-config-check:
	@if [ -x "$(AGK)" ]; then "$(AGK)" check . && \
		"$(AGK)" run decision-log check --json | python3 -I scripts/check_decisions.py; \
	else echo "agent kit not installed: skipping agk check"; fi
	python3 -I scripts/check_ai_config.py

check: lint test strings-check ai-config-check

# A Debug copy records NookBar's drags and posts none (R7); DRAGS=post, which only the owner passes while watching,
# lets the copy run or run-fresh opens move other apps' items. make watch always records.
DRAG_ARGS = $(if $(filter post,$(DRAGS)),-NookBarDrags post)

run: build kill
	open "$(DEBUG_APP)" $(if $(DRAG_ARGS),--args $(DRAG_ARGS))

# LANG is usually set by the shell (en_US.UTF-8), so only an explicit vi or en changes the language for this start.
# One copy runs at a time (ADR-WS-2026-10-23-001): with another copy alive, the new one brings it forward and quits,
# unless SECOND=1 starts it next to that copy.
run-fresh: build kill
	@running=""; for asn in $$(lsappinfo find bundleid=$(APP_ID)); do \
		pid=$$(lsappinfo info -only pid "$$asn" | sed 's/.*=//'); kill -0 "$$pid" 2>/dev/null && running="$$running $$pid"; \
	done; \
	if [ -n "$$running" ] && [ -z "$(SECOND)" ]; then \
		echo "NookBar already runs as process$$running: it opens its Settings and the new copy quits. Quit it first, or add SECOND=1."; \
	fi
	open -n "$(DEBUG_APP)" --args $(if $(filter vi en,$(LANG)),-AppleLanguages "($(LANG))") $(if $(SECOND),-NookBarSecondCopy YES) $(DRAG_ARGS)

# Matches the Debug build however it was started, and waits for it to quit; NookBar quits cleanly on SIGTERM.
kill:
	@pkill -f "$(abspath $(DEBUG_APP))/Contents/MacOS/NookBar" && echo "Stopping the Debug build" || echo "The Debug build is not running"
	@for attempt in 1 2 3 4 5 6 7 8 9 10; do \
		pgrep -f "$(abspath $(DEBUG_APP))/Contents/MacOS/NookBar" >/dev/null || exit 0; sleep 0.5; \
	done; echo "The Debug build is still running"; exit 1

watch:
	WATCH_APP="$(abspath $(DEBUG_APP))/Contents/MacOS/NookBar" scripts/watch.sh

smoke: build
	scripts/smoke.sh

# Read build/snapshots/<lang>/*.png and *.txt to see the interface; the run checks that NookBar's defaults stay as they were.
snapshots: build
	scripts/snapshots.sh

# PERF-09: a Release build for this Mac's chip with a test data folder; results in build/measure/summary.txt. Not in CI.
measure:
	scripts/measure.sh

# SPEC-FURL-2026-11-03-003: results in build/probes/<gate>.json; the run checks that NookBar's defaults stay as they were.
probes: build
	PROBE="$(PROBE)" scripts/probes.sh

probe-grants: build
	scripts/probes.sh --grants

# SPEC-FURL-2026-11-09-005: smoke, snapshots, measure and probes take one run lock that every checkout shares
# (scripts/run-lock.sh). This checks it on copies of the scripts, with stand-ins for the app, open and xcodebuild, so
# that nothing opens on the menu bar; run it when a script changes. Not in make check or CI.
lock-check:
	scripts/check-run-lock.sh

# SPEC-FURL-2026-11-20-004: the launch reading that smoke takes (scripts/launch-reading.sh), the launch scan or the
# retry right after it, on log lines written after NookBar's own, so that nothing opens; run it when that file or
# smoke's use of it changes. Not in make check or CI.
launch-reading-check:
	scripts/check-launch-reading.sh

# SPEC-FURL-2026-11-16-004 and SPEC-FURL-2026-11-18-009: build, test, release, test-one and package-test on saved logs,
# through stand-ins for swift and xcodebuild, so that nothing builds: a test run cut off before its "Test run with"
# summary, a filter that matches no test, or a Swift warning in this checkout's sources must fail them, and a run
# without one must pass. Run it when those recipes or their scripts change. Not in make check or CI
# (ADR-FURL-2026-11-13-002).
test-log-check:
	scripts/test-log-check.sh

# SPEC-FURL-2026-11-30-001: the release notes, the publishing step with a stand-in for gh, the Release workflow's
# permissions and expressions, and the file names in the README, without building or calling GitHub; CASES picks some
# of notes, publish, workflow and readme. Run it when those scripts, the workflow or the README's Install section
# change. Not in make check or CI.
release-scripts-check:
	python3 -I scripts/check_release_scripts.py $(CASES)

logs:
	log stream --level debug --style compact --predicate '$(LOG_PREDICATE)'

logs-recent:
	log show --last $(LAST) --info --debug --style compact --predicate '$(LOG_PREDICATE)'

# One line per value for the app and NookBarScanner: the kind of identity that signed it, never its name or team ID
# (Authority= the name up to its first colon for an identity with a team, such as Apple Development; Authority=other for
# any other identity; Signature=adhoc), whether a team is set, its signature flags and LSMinimumSystemVersion.
# NookBarScanner must be signed as the app is, which the loop checks before codesign --verify, since a changed nested
# signature fails that too. CONFIG=Release also requires the Hardened Runtime and both architectures, runs
# scripts/check-release-bundle.sh (no Mach-O file holds a Debug-only argument, and only NookBarScanner reads other apps
# through Accessibility), and last requires a team, which the Apple Development identity that Config/Local.xcconfig
# names gives it (ADR-FURL-2026-11-13-002).
sign-check:
	@signer=""; for part in "app=$(APP)" "service=$(SERVICE)"; do \
		label="$${part%%=*}"; path="$${part#*=}"; \
		info="$$(codesign --display --verbose=2 "$$path" 2>&1)"; \
		authority="$$(sed -n 's/^Authority=//p' <<<"$$info" | head -n 1)"; \
		team="$$(sed -n 's/^TeamIdentifier=//p' <<<"$$info" | head -n 1)"; \
		[ "$$team" != "not set" ] || team=""; \
		if [ -n "$$authority" ] && [ -n "$$team" ] && [ "$${authority#*:}" != "$$authority" ]; then \
			echo "$$label: Authority=$${authority%%:*}"; \
		elif [ -n "$$authority" ]; then echo "$$label: Authority=other"; \
		elif grep -q '^Signature=adhoc' <<<"$$info"; then echo "$$label: Signature=adhoc"; \
		else echo "$$label: not signed: $$path" >&2; exit 1; fi; \
		if [ -n "$$team" ]; then echo "$$label: TeamIdentifier set"; else echo "$$label: TeamIdentifier not set"; fi; \
		echo "$$label: $$(grep -o 'flags=0x[0-9a-f]*([^)]*)' <<<"$$info" | head -n 1)"; \
		echo "$$label: LSMinimumSystemVersion=$$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$$path/Contents/Info.plist")"; \
		if [ "$$label" = app ]; then signer="$$authority|$$team"; \
		elif [ "$$authority|$$team" = "$$signer" ]; then echo "service: signed as the app is"; \
		else echo "NookBarScanner is not signed as the app is: both targets take Config/Signing.xcconfig" >&2; exit 1; fi; \
	done
	@codesign --verify --deep --strict "$(APP)"
	@if [ "$(CONFIG)" = Release ]; then \
		codesign --display --verbose=2 "$(APP)" 2>&1 | grep -q '^CodeDirectory.*flags=.*runtime' \
			|| { echo "The Release app is not signed with the Hardened Runtime" >&2; exit 1; }; \
		archs="$$(lipo -archs "$(APP)/Contents/MacOS/NookBar")"; \
		for arch in arm64 x86_64; do \
			grep -qw "$$arch" <<<"$$archs" || { echo "The Release app lacks $$arch ($$archs)" >&2; exit 1; }; \
		done; \
		echo "release: Hardened Runtime, $$archs"; \
		scripts/check-release-bundle.sh "$(APP)" || exit 1; \
		team="$$(codesign --display --verbose=2 "$(APP)" 2>&1 | sed -n 's/^TeamIdentifier=//p' | head -n 1)"; \
		if [ -z "$$team" ] || [ "$$team" = "not set" ]; then \
			echo "The Release app has no team: Config/Local.xcconfig names no Apple Development identity and team" \
				"(in a worktree, copy it from the main checkout)" >&2; exit 1; \
		fi; \
		echo "release: signed with a team"; \
	fi

bundle-tree:
	@test -d "$(APP)" || { echo "No $(APP); run make build or make release first"; exit 2; }
	@cd "$(dir $(APP))" && find NookBar.app -maxdepth 4 -not -path '*/_CodeSignature*' | sort

reset-permissions:
	tccutil reset All $(APP_ID)

# Data goes to the Trash rather than being deleted, and the defaults are saved there before they are cleared.
reset-data: kill
	@if [ -d "$(DATA_DIR)" ]; then \
		mv "$(DATA_DIR)" "$(HOME)/.Trash/$(APP_ID)-$$(date +%Y%m%d-%H%M%S)" && echo "Moved $(DATA_DIR) to the Trash"; \
	else echo "No data folder at $(DATA_DIR)"; fi
	@if defaults read $(APP_ID) >/dev/null 2>&1; then \
		backup="$(HOME)/.Trash/$(APP_ID)-defaults-$$(date +%Y%m%d-%H%M%S).plist"; \
		defaults export $(APP_ID) "$$backup" && defaults delete $(APP_ID) && echo "Saved the defaults to $$backup and cleared them"; \
	else echo "No defaults for $(APP_ID)"; fi

clean:
	rm -rf build NookBarKit/.build
