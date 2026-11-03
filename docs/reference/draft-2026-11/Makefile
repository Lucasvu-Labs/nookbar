# Terminal and CI shortcuts around xcodebuild. NookBar.xcodeproj stays the source of truth: open it in Xcode for
# day-to-day work, and add targets, capabilities and signing there.

ifneq (,$(wildcard /Applications/Xcode.app/Contents/Developer))
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
endif

PROJECT := NookBar.xcodeproj
SCHEME := NookBar
DERIVED_DATA := build/DerivedData
XCODEBUILD := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -destination 'platform=macOS' -derivedDataPath $(DERIVED_DATA)
SOURCES := NookBar NookBarScanner NookBarKit

APP_ID := com.lucasvu-labs.nookbar
CONFIG ?= Debug
APP := $(DERIVED_DATA)/Build/Products/$(CONFIG)/NookBar.app
DEBUG_APP := $(DERIVED_DATA)/Build/Products/Debug/NookBar.app
DATA_DIR := $(HOME)/Library/Application Support/$(APP_ID)
LOG_PREDICATE := subsystem BEGINSWITH "$(APP_ID)"
LAST ?= 30m
INTERMEDIATES := $(DERIVED_DATA)/Build/Intermediates.noindex

.PHONY: help build release test package-test lint format run clean \
	logs logs-recent run-fresh kill url test-one coverage strings strings-in-sync strings-check sign-check bundle-tree \
	reset-permissions reset-data reset-positions

help:
	@echo "Build and test"
	@echo "  make build              Debug build of NookBar.app with NookBarScanner, signed to run locally"
	@echo "  make release            Release build (universal, hardened runtime)"
	@echo "  make test               NookBarKit tests through the NookBar scheme, as CI runs them"
	@echo "  make package-test       NookBarKit tests with SwiftPM only, without building the app"
	@echo "  make test-one FILTER=x  Only the NookBarKit tests whose name matches x"
	@echo "  make coverage           NookBarKit tests with a per-file coverage report"
	@echo "  make lint | format      swift-format, strict lint or in place"
	@echo "  make strings            Add new interface strings to the String Catalogs after a build"
	@echo "  make strings-check      Check that the String Catalogs match the code and are fully translated"
	@echo "Run and debug"
	@echo "  make run                Debug build, then open the app"
	@echo "  make run-fresh          Quit the Debug build and start it again; LANG=vi|en, SECOND=1 starts it next to another"
	@echo "                         copy of NookBar, such as a Release build (otherwise that copy opens its Settings)"
	@echo "  make kill               Quit the Debug build (never an installed copy)"
	@echo "  make url URL=nookbar://x Send a nookbar:// link to the Debug build (toggle, show?seconds=10, search, settings…)"
	@echo "  make logs               Stream NookBar's logs, debug level included"
	@echo "  make logs-recent        Show the last 30 minutes of logs (LAST=2h for more)"
	@echo "  make sign-check         Signatures and entitlements of the app and NookBarScanner (CONFIG=Release)"
	@echo "  make bundle-tree        What the app bundle contains (CONFIG=Release)"
	@echo "Reset"
	@echo "  make reset-permissions  Forget NookBar's privacy permissions (Accessibility, Screen Recording…)"
	@echo "  make reset-data         Move NookBar's settings, profiles and rules to the Trash; save and clear its defaults"
	@echo "  make reset-positions    Forget where NookBar's own items sit, so they start next to each other again"
	@echo "  make clean              Remove build/"

build:
	$(XCODEBUILD) -configuration Debug build

release:
	$(XCODEBUILD) -configuration Release build

test:
	$(XCODEBUILD) test

package-test:
	swift test --package-path NookBarKit

test-one:
	@test -n "$(FILTER)" || { echo "usage: make test-one FILTER=ArrangementPlanner"; exit 2; }
	swift test --package-path NookBarKit --filter "$(FILTER)"

# SwiftPM builds one test bundle per test target; the report merges them.
coverage:
	swift test --package-path NookBarKit --enable-code-coverage
	@bin="$$(swift build --package-path NookBarKit --show-bin-path)"; objects=""; \
	for bundle in "$$bin"/*Tests.xctest; do objects="$$objects -object $$bundle/Contents/MacOS/$$(basename $$bundle .xctest)"; done; \
	xcrun llvm-cov report $$objects -instr-profile "$$bin/codecov/default.profdata" \
		-ignore-filename-regex '(/Tests/|/\.build/)' -show-region-summary=false -show-branch-summary=false

lint:
	xcrun swift-format lint --strict --recursive --parallel $(SOURCES)

format:
	xcrun swift-format format --in-place --recursive --parallel $(SOURCES)

# Xcode adds new strings to the catalogs when you build in the IDE; a command line build only extracts them.
UI_CATALOG := NookBarKit/Sources/NookBarUI/Resources/Localizable.xcstrings
APP_CATALOG := NookBar/Localizable.xcstrings
UI_STRINGS = $$(find $(INTERMEDIATES)/NookBarKit.build/Debug/NookBarUI-t.build -name '*.stringsdata')
APP_STRINGS = $$(find $(INTERMEDIATES)/NookBar.build/Debug/NookBar.build -name '*.stringsdata')
CATALOG_COPIES := build/strings-check

strings: build
	xcrun xcstringstool sync $(UI_CATALOG) --stringsdata $(UI_STRINGS)
	xcrun xcstringstool sync $(APP_CATALOG) --stringsdata $(APP_STRINGS)

# Every string in the code is in a catalog: syncing copies of the catalogs, named as the originals since the name
# is the table, changes nothing (ADR-WS-2026-10-22-004). CI runs it after make test, which checks the translations.
strings-in-sync: build
	@mkdir -p $(CATALOG_COPIES)/ui $(CATALOG_COPIES)/app
	@cp $(UI_CATALOG) $(CATALOG_COPIES)/ui/ && cp $(APP_CATALOG) $(CATALOG_COPIES)/app/
	@xcrun xcstringstool sync $(CATALOG_COPIES)/ui/Localizable.xcstrings --stringsdata $(UI_STRINGS)
	@xcrun xcstringstool sync $(CATALOG_COPIES)/app/Localizable.xcstrings --stringsdata $(APP_STRINGS)
	@cmp -s $(CATALOG_COPIES)/ui/Localizable.xcstrings $(UI_CATALOG) \
		&& cmp -s $(CATALOG_COPIES)/app/Localizable.xcstrings $(APP_CATALOG) \
		|| { echo "The String Catalogs do not match the code: run make strings, then translate the new keys."; exit 1; }
	@echo "The String Catalogs match the code."

# The catalogs match the code, and StringCatalogTests finds a reviewed translation for every entry.
strings-check: strings-in-sync
	swift test --package-path NookBarKit --filter StringCatalogTests

run: build
	open $(DEBUG_APP)

# LANG is usually set by the shell (en_US.UTF-8), so only an explicit vi or en changes the app's language. One copy
# runs at a time (ADR-WS-2026-10-23-001): with another copy alive, such as a Release build, the new one brings it
# forward and quits, unless SECOND=1 starts it next to that copy. Launch Services may list the copy kill just ended.
run-fresh: build kill
	@running=""; for asn in $$(lsappinfo find bundleid=$(APP_ID)); do \
		pid=$$(lsappinfo info -only pid "$$asn" | sed 's/.*=//'); kill -0 "$$pid" 2>/dev/null && running="$$running $$pid"; \
	done; \
	if [ -n "$$running" ] && [ -z "$(SECOND)" ]; then \
		echo "Another copy of NookBar runs as process$$running: it opens its Settings and the new copy quits. Quit it first, or add SECOND=1."; \
	fi
	open -n $(DEBUG_APP) --args $(if $(filter vi en,$(LANG)),-AppleLanguages "($(LANG))") $(if $(SECOND),-NookBarSecondCopy YES)

# Matches the Debug build however it was started, by relative or absolute path, and waits for it to quit.
kill:
	-pkill -f "$(DEBUG_APP)/Contents/MacOS/NookBar"
	@for attempt in 1 2 3 4 5 6 7 8 9 10; do \
		pgrep -f "$(DEBUG_APP)/Contents/MacOS/NookBar" >/dev/null || exit 0; sleep 0.5; \
	done; echo "The Debug build is still running"; exit 1

url:
	@test -n "$(URL)" || { echo "usage: make url URL=nookbar://toggle"; exit 2; }
	open -a "$(abspath $(DEBUG_APP))" "$(URL)"

logs:
	log stream --level debug --style compact --predicate '$(LOG_PREDICATE)'

logs-recent:
	log show --last $(LAST) --info --debug --style compact --predicate '$(LOG_PREDICATE)'

sign-check:
	codesign --display --verbose=2 --entitlements - "$(APP)"
	codesign --display --verbose=2 "$(APP)/Contents/XPCServices/NookBarScanner.xpc"
	codesign --verify --deep --strict --verbose=2 "$(APP)"

bundle-tree:
	find "$(APP)" -maxdepth 4 -not -path '*/_CodeSignature*' | sed 's|^$(APP)|NookBar.app|' | sort

reset-permissions:
	-tccutil reset Accessibility $(APP_ID)
	-tccutil reset ScreenCapture $(APP_ID)
	-tccutil reset Location $(APP_ID)
	-tccutil reset BluetoothAlways $(APP_ID)

# Data goes to the Trash rather than being deleted, and the defaults are saved there before they are cleared.
reset-data: kill
	@if [ -d "$(DATA_DIR)" ]; then \
		osascript -e 'tell application "Finder" to delete (POSIX file "$(DATA_DIR)" as alias)' >/dev/null && echo "Moved $(DATA_DIR) to the Trash"; \
	else echo "No data folder at $(DATA_DIR)"; fi
	@backup="$(HOME)/.Trash/$(APP_ID)-defaults-$$(date +%Y%m%d-%H%M%S).plist"; \
	if defaults export $(APP_ID) "$$backup" 2>/dev/null; then defaults delete $(APP_ID) >/dev/null 2>&1; echo "Saved and cleared defaults ($$backup)"; \
	else echo "No defaults for $(APP_ID)"; fi

# macOS keeps status item positions in NookBar's defaults; without them NookBar's items start next to each other again.
reset-positions: kill
	-defaults delete $(APP_ID) "NSStatusItem Preferred Position FurlMaster"
	-defaults delete $(APP_ID) "NSStatusItem Preferred Position FurlHiddenDivider"
	-defaults delete $(APP_ID) "NSStatusItem Preferred Position FurlAlwaysHiddenDivider"

clean:
	rm -rf build
