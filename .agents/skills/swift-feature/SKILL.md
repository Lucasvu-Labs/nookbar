---
name: swift-feature
description: Implement or fix NookBar behavior in NookBarKit (Core, Platform, UI, ScannerInterface, Storage and their tests), the NookBar app target or the NookBarScanner service, keeping the layer rules, the safety rules, the String Catalogs, the tests and the docs in step. Use for any change in NookBarKit/, NookBar/ or NookBarScanner/.
---

# Swift feature

`AGENTS.md` owns the safety rules, the layer rules, the verification tiers and the review gate. This skill is the working order for a code change.

## Steps
1. Read the records in `DECISIONS.md` that apply, the workspace rules `AGENTS.md` restates, and `docs/architecture.md` for the owning module, port and wiring. A plan-first request, or a broad or unclear change, goes through `planning-workflow`; a bug starts with `root-cause-debugging`.
2. Start from the closest existing piece and name it in your reuse decision: a port in `NookBarCore/Ports.swift` and its adapter in `NookBarPlatform` for system access, `NookBarRuntime` for wiring, `MenuAction` for menu items, `SettingsModel`, `AboutModel` and `SettingsWindowController` for Settings, `PermissionsModel` for a feature that needs a permission (it asks on Allow…, ADR-FURL-2026-11-07-001), `LoginItemModel` and `WelcomeModel`, `ZonesController` and `StatusItemHosting` for NookBar's own status items and the zones (ADR-FURL-2026-11-08-002), `LayoutController`, `EventDragger` and `DragSafety` for moving items and the saved layout (ADR-FURL-2026-11-08-003, proposed: only `EventDragger` posts events), `DataStore`, `SettingsFile` and `ProfilesFile` for data, the fakes in the test targets for tests (`ZoneFakes.swift` lays a menu bar out as macOS 27.2 did; `LayoutFakes.swift` rearranges one as a ⌘-drag would). `docs/reference/` explains intent only: never build, import or copy from it (ADR-FURL-2026-11-03-001).
3. Before writing code, check the change against `AGENTS.md` "Safety": anything that hides or moves other apps' items, posts events, calls a private macOS API, runs a shell command, asks for a permission or touches the owner's defaults or data goes to the plan, and the owner decides it.
4. Put each piece in its layer:
   - Core: values, pure rules and ports; Foundation only, `Sendable` values.
   - Storage: data files through `DataStore` in the folder it is given, behind Core ports such as `SettingsStoring`; it logs nothing itself.
   - Platform: the macOS adapter behind a port. Accessibility, the window server, events, processes, XPC, defaults and private APIs live only here, private ones behind one adapter with a public-API fallback. The one exception is reading other apps through Accessibility, which only `NookBarScanning`, linked by NookBarScanner alone, does (ADR-FURL-2026-11-08-001).
   - UI: views, menus and state objects, on the main actor by default. They take adapters as `any <Port>` from the composition root and never call what Platform owns; `UIBoundaryTests` scans for it.
   - App target: `NookBarRuntime` wires a new adapter into the UI; `AppDelegate.main()` keeps the single-copy check first.
   - NookBarScanner: work that may hang, behind the protocol in `NookBarScannerInterface`, with its logic in `NookBarScanning`, tested with fakes in `NookBarScanningTests`.
   Interface text: English in the code, looked up with `bundle: .module` in `NookBarUI` (the app target's own text goes to `NookBar/Localizable.xcstrings`). Run `make strings`, then give every new key a reviewed Vietnamese translation (state `translated`) in the same change (ADR-WS-2026-10-22-004).
5. Concurrency: keep code on the actor it runs on. Prefer `nonisolated` on pure helpers over broader annotations, `MainActor.assumeIsolated` only in callbacks that AppKit or Dispatch deliver on the main queue. Main-actor code that awaits an injected nonisolated closure can go on off the main thread in the app, though no SwiftPM test shows it: await through `pause` (a `@concurrent` function) and check with `make smoke`. A warning is a build error: fix the cause.
6. Write Swift Testing tests in `NookBarCoreTests`, `NookBarPlatformTests` or `NookBarUITests`, with fakes and a defaults suite of their own (removed afterwards), never NookBar's real defaults, data folder or other apps:
   - Write the test first and see it fail because the behavior is missing, not because of a compile error.
   - Test through the smallest public piece and assert outcomes; write expected values as literals.
   - For each safety check the change touches, ask whether a test would fail if the check were removed. If none would, add one.
   - Wait for a condition with a bounded poll, not a fixed sleep. Never weaken an assertion or delete a test to make it pass.
7. Verify by tier: `make test-one FILTER=<Suite>` while iterating, then `make format` and `make check`; `make build` with zero warnings and `make smoke` when the app target or its wiring changed; `make snapshots` when a window, pane or menu changed, then read the PNGs and their `.txt` in `build/snapshots/en` and `vi` (a new window or state gets its picture in `NookBar/NookBarSnapshots.swift` and its files in `scripts/snapshots.sh`); `make release` and `make sign-check CONFIG=Release` for V3; `make measure` when a change can cost memory, CPU, wakeups or launch time. `make run` opens the Debug build for the owner; quit it with `make kill`.
8. Update `README.md` and `docs/architecture.md` where behavior or structure changed, add a line under `## [Unreleased]` in `CHANGELOG.md` for every change a user can see, and record a new owner decision in `decisions/` (`agk run decision-log check --update`).
9. Review with the kit's review contract and `.agents/review/contract.md`, adding `.agents/review/security.md` when it lists what the change touches. For V3, send the Review Packet to `code-reviewer` once; send it only the delta afterwards.
10. Report in chat, in Vietnamese: what changed, the commands and their results, the review result, what was skipped and the remaining risk. Commit, push or release only on the owner's word.
