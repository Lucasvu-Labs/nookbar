---
id: ADR-FURL-2026-11-13-002
status: accepted
date: 2026-11-13
decision-makers: [owner]
scope: ["NookBar.xcodeproj/**", "NookBar/**", "NookBarScanner/**", "NookBarKit/**", "Config/**", "Makefile", "scripts/**", ".github/workflows/**", ".swift-format", ".editorconfig", ".gitignore"]
supersedes: [ADR-FURL-2026-11-03-003]
superseded-by:
refs: ["owner 2026-11-13: 'đổi sign cert luôn a có tạo apple develop sign rồi bản cá nhân thôi ko cần ký HOC nữa'", "owner option card 2026-11-13: 'Anh ghi vào Local.xcconfig'", "owner option card 2026-11-13: 'Ký Apple Development'", "owner option card 2026-11-13: 'Ad hoc như cũ'", SPEC-FURL-2026-11-13-005, ADR-WS-2026-10-22-001]
---

# NookBar's project layout, Apple Development signing and tooling

## Rule

Keep NookBar.xcodeproj (Xcode 16 format, synchronized folders, shared scheme) with the app, NookBarScanner and NookBarKit. The app and NookBarScanner sign through Config/Signing.xcconfig: the Apple Development identity Config/Local.xcconfig names, else ad hoc. Release keeps the Hardened Runtime.

## Context

ADR-FURL-2026-11-03-003 set NookBar's project layout, signing and tooling on 2026-11-03. Debug builds signed through `Config/Signing.xcconfig` with the identity the uncommitted `Config/Local.xcconfig` names, a self-signed one on the owner's Mac, and Release builds stayed ad hoc, with the Hardened Runtime, until a Developer ID team exists. macOS keys the Accessibility, Screen Recording and Automation grants to the code signature's designated requirement (TN3127), so an ad hoc Release lost them at every build and never shared the Debug build's. On 2026-11-13 the owner made an Apple Development certificate for a personal team and asked to sign with it and to stop signing ad hoc. Three option cards that day settled where the team ID lives, whether Release signs with the identity and what CI does. This record restates every part of ADR-FURL-2026-11-03-003 that still holds and changes its signing.

## Decision

- `NookBar.xcodeproj` is committed and is the source of truth, written in the Xcode 16 format (`objectVersion 77`) so that CI runners with Xcode 26 open it, with synchronized folders `NookBar/` and `NookBarScanner/` and the shared `NookBar` scheme, which builds the app and runs NookBarKit's tests. Targets, capabilities and signing change in Xcode, and the project diff is reviewed.
- Targets: `NookBar`, a thin app target (the agent app, `LSUIElement`; `AppDelegate` and the composition root `NookBarRuntime`), and `NookBarScanner` (XPC service in `Contents/XPCServices`). Bundle IDs `com.lucasvu-labs.nookbar` and `com.lucasvu-labs.nookbar.NookBarScanner`.
- `NookBarKit` (`swift-tools-version: 6.2`, `.macOS(.v26)`), one module per layer: `NookBarCore`, `NookBarPlatform`, `NookBarUI` (Core only), `NookBarScannerInterface`; other layers join with their first code. Swift 6, the upcoming features `NonisolatedNonsendingByDefault`, `InferIsolatedConformances` and `MemberImportVisibility`, warnings as errors, NookBarUI and the app target on the main actor by default. No third-party dependency.
- Differences from ADR-WS-2026-10-22-001, by the owner's choice: deployment target macOS 26.0 instead of 14.0 (ADR-FURL-2026-11-30-001); the Hardened Runtime only in Release; and the PNG app icon set until an Icon Composer icon exists.
- Signing: `Config/Signing.xcconfig` is the base configuration of both targets in Debug and in Release (`CODE_SIGN_IDENTITY = -`, `ENABLE_HARDENED_RUNTIME = NO`, `#include? "Local.xcconfig"`), so NookBarScanner always carries the app's signature. The uncommitted `Config/Local.xcconfig` names this Mac's identity: on the owner's Mac `CODE_SIGN_IDENTITY = Apple Development` and the `DEVELOPMENT_TEAM` of the owner's personal team. `CODE_SIGN_STYLE` stays Manual, with no provisioning profile. The team ID never goes into git, a log or a chat.
- The Release configurations of both targets set `ENABLE_HARDENED_RUNTIME = YES` in the project, which takes precedence over the file, and Release is universal. Debug keeps the Hardened Runtime off: with it on, macOS refused the Debug build's own `NookBar.debug.dylib` signed by a self-signed identity, which has no Team ID, and ad hoc and self-signed signatures remain the fallback.
- Without `Config/Local.xcconfig` (CI, a clone, a worktree without a copy), both configurations sign ad hoc. CI keeps building that way and never holds a certificate.
- `make sign-check` prints the kind of identity that signed the app and NookBarScanner (the part of the name of an identity with a team before its first colon, such as `Apple Development`; `other` for any other identity; `Signature=adhoc`) and whether a team is set, never the name or the team ID. It fails when NookBarScanner is not signed as the app is, and with `CONFIG=Release` it runs the bundle checks first, then fails when the app has no team.
- `make measure` builds its Release ad hoc whatever `Config/Local.xcconfig` names, and stops when that build is not ad hoc, so the build it measures never shares the Debug build's Accessibility grant.
- The app's code-signing requirement on its connection to NookBarScanner stays the service's identifier alone (SCAN-07), since the ad hoc fallback still needs it.
- Interface text follows ADR-WS-2026-10-22-004: NookBarUI's catalog through `bundle: .module`, the app target's `Localizable.xcstrings` and `InfoPlist.xcstrings`; `StringCatalogTests` and `make strings-in-sync`.
- The Makefile wraps `xcodebuild` and sets `DEVELOPER_DIR` to Xcode when `xcode-select` points at the Command Line Tools; `make check` is `lint`, `test`, `strings-check` and `ai-config-check`, and must pass; `make smoke` checks the running Debug build. CI runs `make lint`, `make test`, `make strings-in-sync` and `make ai-config-check` on macOS for every push and pull request to develop and main.

## Rejected alternatives

- `DEVELOPMENT_TEAM` committed in `Config/Signing.xcconfig`: every worktree would sign without a copy of `Config/Local.xcconfig`, but the team ID would be public once pushed, and CI and other Macs would have to force ad hoc (owner option card).
- Release ad hoc until a Developer ID team exists: Release builds would keep losing their grants at every build and never share the Debug build's (owner option card).
- CI builds without a signature (`CODE_SIGNING_ALLOWED=NO`): a configuration only CI runs, for no gain (owner option card).
- Automatic signing: it needs the Apple account in Xcode, `-allowProvisioningUpdates`, provisioning profiles and the network at build time.
- The Makefile looking for the certificate in the keychain: it reads the keychain, which agents may not, and hides the choice from Xcode.
- One xcconfig per configuration, or `[config=Debug]` conditions in one file: more files, or a condition not checked with Xcode, for the same effect.
- `objectVersion 90`, as clarify has: possibly readable only by Xcode 27, which CI runners may not have.
- A generated project (XcodeGen, as switchboard has): rejected by ADR-WS-2026-10-22-001.
- The Hardened Runtime in Debug with the debug dylib turned off: SwiftUI previews of the app target would stop working (owner option card, 2026-11-03).
- `swift-tools-version: 6.4`: CI would need Xcode 27.

## Consequences

- On the owner's Mac, Debug and Release builds of every checkout that has a copy of `Config/Local.xcconfig` carry one designated requirement, so macOS keeps the grants across builds and both configurations share them. Grants given to the earlier self-signed identity do not match it: the owner resets them once (`make reset-permissions`) and grants them again.
- The first build with the key may ask whether codesign may use it.
- Xcode decides whether to copy NookBarScanner into the app from its state when a build starts, so after the identity changes the first Release build would seal the copy signed the old way; `make release` removes the copy first, and `make sign-check` names any mismatch. Debug copies it in every build.
- A worktree without a copy of `Config/Local.xcconfig` builds ad hoc, and `make sign-check CONFIG=Release` says what is missing after the bundle checks.
- A Release signed with Apple Development runs on this Mac only: shipping NookBar follows ADR-FURL-2026-11-30-001, which releases files signed ad hoc until a Developer ID exists.
- S0's G6 result came from a self-signed Debug build; Apple Development builds are not measured, and G6 stays off by default.
- Xcode still adds `get-task-allow` to builds made outside an archive, as before.

## Confirmation

`make check`, `make sign-check` and `make sign-check CONFIG=Release` (which fails without a team), `make measure` (which stops when its build is not ad hoc), CI, and review of the `project.pbxproj`, `Config/Signing.xcconfig` and `Package.swift` diffs.

## Revisit when

The owner sets up a Developer ID team (Release then signs with it and is notarized, and the code-signing requirement on NookBarScanner may name the team), Apple Development signing needs a provisioning profile, Apple changes the project format again, or CI runners all carry Xcode 27.
