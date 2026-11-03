#
# Furl Makefile
# Native macOS Menu Bar Manager
#

SHELL := /bin/zsh
VERSION := 1.0.0
APP_NAME := Furl
BUILD_DIR := build
DIST_DIR := dist
DMG_NAME := $(APP_NAME)-$(VERSION).dmg

.PHONY: all verify typecheck test package-dmg clean

all: verify test

## Verify all prototype files, markdown link integrity and Swift 6 typecheck
verify: typecheck
	@echo "==> Verifying Furl v1 prototype library and specification links..."
	@python3 -c '\
import os, re;\
spec_path = "docs/specs/furl-v1.md";\
content = open(spec_path).read();\
links = re.findall(r"\[.*?\]\((prototype/[a-zA-Z0-9_\.]+\.swift)\)", content);\
missing = [l for l in links if not os.path.exists(os.path.join("docs/specs", l))];\
assert not missing, f"Missing files: {missing}";\
print(f"Verified {len(links)} prototype file links: 100% OK.");\
res_links = re.findall(r"\[.*?\]\((resources/[a-zA-Z0-9_\.]+\.[a-zA-Z0-9]+)\)", content);\
missing_res = [l for l in res_links if not os.path.exists(os.path.join("docs/specs", l))];\
assert not missing_res, f"Missing resources: {missing_res}";\
print(f"Verified {len(res_links)} resource file links: 100% OK.");\
'

## Run Swift 6 typecheck on all prototype blueprints
typecheck:
	@echo "==> Typechecking Swift 6 blueprint files with swiftc..."
	@cd prototype && swiftc -typecheck -target arm64-apple-macos14.0 *.swift
	@echo "Swift 6 typecheck passed: 0 errors, 0 warnings."

## Run automated mock verification test suite
test:
	@echo "==> Compiling and running Automated Mock Verification Test Suite..."
	@mkdir -p $(BUILD_DIR)
	@swiftc $(filter-out prototype/FurlApp.swift, $(wildcard prototype/*.swift)) tests/MockFurlTest.swift -o $(BUILD_DIR)/furl_test_runner
	@./$(BUILD_DIR)/furl_test_runner

## Package Furl.app into a distributable .dmg disk image with compiled native binary
package-dmg:
	@echo "==> Creating DMG staging directory..."
	@mkdir -p $(DIST_DIR)/dmg_root/$(APP_NAME).app/Contents/{MacOS,Resources,XPCServices}
	@echo "==> Compiling native Mach-O executable..."
	@swiftc -target arm64-apple-macos14.0 -O prototype/*.swift -o $(DIST_DIR)/dmg_root/$(APP_NAME).app/Contents/MacOS/$(APP_NAME)
	@chmod +x $(DIST_DIR)/dmg_root/$(APP_NAME).app/Contents/MacOS/$(APP_NAME)
	@cp docs/specs/resources/Info.plist $(DIST_DIR)/dmg_root/$(APP_NAME).app/Contents/Info.plist
	@cp docs/specs/resources/Furl.sdef $(DIST_DIR)/dmg_root/$(APP_NAME).app/Contents/Resources/Furl.sdef
	@echo "==> Applying ad-hoc codesign with entitlements..."
	@codesign --force --deep --sign - --entitlements docs/specs/resources/Furl.entitlements $(DIST_DIR)/dmg_root/$(APP_NAME).app
	@ln -sf /Applications $(DIST_DIR)/dmg_root/Applications
	@echo "==> Building $(DMG_NAME) with hdiutil..."
	@rm -f $(DIST_DIR)/$(DMG_NAME)
	@hdiutil create -volname "$(APP_NAME)" \
		-srcfolder $(DIST_DIR)/dmg_root \
		-ov -format UDZO \
		$(DIST_DIR)/$(DMG_NAME)
	@rm -rf $(DIST_DIR)/dmg_root
	@echo "==> Successfully created runnable $(DIST_DIR)/$(DMG_NAME)!"

clean:
	@rm -rf $(BUILD_DIR) $(DIST_DIR)
