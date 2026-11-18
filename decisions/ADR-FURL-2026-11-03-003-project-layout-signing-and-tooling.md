---
id: ADR-FURL-2026-11-03-003
status: superseded
date: 2026-11-03
decision-makers: [owner]
scope: ["NookBar.xcodeproj/**", "NookBar/**", "NookBarScanner/**", "NookBarKit/**", "Config/**", "Makefile", "scripts/**", ".github/workflows/**", ".swift-format", ".editorconfig", ".gitignore"]
supersedes: []
superseded-by: ADR-FURL-2026-11-13-002
refs: ["owner option card 2026-11-03: 'Em viết theo template Xcode 27'", "owner option card 2026-11-03: 'Tắt ở Debug như clarify'", "owner option card 2026-11-03: 'Giữ bộ PNG, .icon làm sau'", "owner plan approval 2026-11-03", SPEC-FURL-2026-11-03-002, ADR-WS-2026-10-22-001]
---

# NookBar's project layout, signing and tooling

## Rule

Keep NookBar.xcodeproj (Xcode 16 format, synchronized folders, shared NookBar scheme) with a thin app target, NookBarScanner and NookBarKit, one module per layer. Debug signs through Config/Signing.xcconfig; Release keeps the Hardened Runtime. make check must pass.

## Context

ADR-WS-2026-10-22-001 set the layout of the owner's native Mac apps for furl, NookBar's earlier name, and purgr. NookBar's identity record says that workspace rules bind it only as restated in its own records or `AGENTS.md`. Since that record, clarify and switchboard added what a working day needs: a Debug build signed with a stable identity, so that macOS keeps the Accessibility and Screen Recording grants across builds (TCC follows the designated requirement, TN3127), `make check`, `make watch`, and warnings as errors. On 2026-11-03 the owner chose this setup for NookBar's fresh skeleton, with three changes to the workspace record.

## Decision

- `NookBar.xcodeproj` is committed and is the source of truth, written in the Xcode 16 format (`objectVersion 77`) so that CI runners with Xcode 26 open it, with synchronized folders `NookBar/` and `NookBarScanner/` and the shared `NookBar` scheme, which builds the app and runs `NookBarCoreTests`, `NookBarPlatformTests` and `NookBarUITests`. Targets, capabilities and signing change in Xcode, and the project diff is reviewed.
- Targets: `NookBar` (the agent app, `LSUIElement`; `AppDelegate` and the composition root `NookBarRuntime`) and `NookBarScanner` (XPC service in `Contents/XPCServices`). Bundle IDs `com.lucasvu-labs.nookbar` and `com.lucasvu-labs.nookbar.NookBarScanner`.
- `NookBarKit` (`swift-tools-version: 6.2`, `.macOS(.v26)`): `NookBarCore`, `NookBarPlatform`, `NookBarUI` (Core only), `NookBarScannerInterface`; other layers join with their first code. Swift 6, the upcoming features `NonisolatedNonsendingByDefault`, `InferIsolatedConformances` and `MemberImportVisibility`, warnings as errors, NookBarUI and the app target on the main actor by default. No third-party dependency.
- Differences from ADR-WS-2026-10-22-001, by the owner's choice: deployment target macOS 26.0 instead of 14.0 (ADR-FURL-2026-11-03-002); the Hardened Runtime only in Release, because a Debug build signed by a self-signed identity cannot load its own debug dylib with it on, as in clarify and switchboard; and the PNG app icon set until an Icon Composer icon exists.
- Signing: `Config/Signing.xcconfig` is the Debug base configuration of both targets (ad hoc, Hardened Runtime off, `#include? "Local.xcconfig"`); the uncommitted `Config/Local.xcconfig` names this Mac's identity. Release, set in the targets, is ad hoc with the Hardened Runtime and universal until a Developer ID team exists. `CODE_SIGN_STYLE` is Manual with no team.
- Interface text follows ADR-WS-2026-10-22-004: NookBarUI's catalog through `bundle: .module`, the app target's `Localizable.xcstrings` and `InfoPlist.xcstrings`; `StringCatalogTests` and `make strings-in-sync`.
- The Makefile wraps `xcodebuild` and sets `DEVELOPER_DIR` to Xcode when `xcode-select` points at the Command Line Tools; `make check` is `lint`, `test`, `strings-check` and `ai-config-check`; `make smoke` checks the running Debug build. CI runs `make lint`, `make test`, `make strings-in-sync` and `make ai-config-check` on macOS for every push and pull request to develop and main.

## Rejected alternatives

- `objectVersion 90`, as clarify has: possibly readable only by Xcode 27, which CI runners may not have.
- A generated project (XcodeGen, as switchboard has): rejected by ADR-WS-2026-10-22-001.
- The Hardened Runtime in Debug with the debug dylib turned off: SwiftUI previews of the app target would stop working (owner option card).
- Automatic signing with an Apple Development team: the owner has no paid developer account in use.
- `swift-tools-version: 6.4`: CI would need Xcode 27.

## Consequences

- A clean clone builds ad hoc; a Mac that names its identity in `Config/Local.xcconfig` keeps its permissions across builds.
- Release builds are not notarized until the release spec adds Developer ID signing.

## Confirmation

`make check`, `make sign-check` and `make sign-check CONFIG=Release`, CI, and review of `project.pbxproj` and `Package.swift` diffs.

## Revisit when

The owner sets up a Developer ID team, Apple changes the project format again, or CI runners all carry Xcode 27.
