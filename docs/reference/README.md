# Reference material (reading only)

Nothing in this folder is built, linted, searched by the agent kit or imported, and new code never copies from it (ADR-FURL-2026-10-21-002, ADR-FURL-2026-11-03-001). Read it for intent, formulas and edge cases; write NookBar's code from its own specification and Apple's documentation.

| Path | What it is |
| --- | --- |
| `draft-2026-11/` | The first Xcode draft of NookBar (2026-10-22 to 2026-11-03), written by another agent and never committed before it moved here. Its files keep the paths they had at the repository root: `NookBar.xcodeproj`, `NookBar/`, `NookBarScanner/`, `NookBarKit/`, `Makefile`, `.github/workflows/ci.yml` and `.swift-format`. |
| `draft-2026-11/docs/specs/` | The product idea spec (`furl-v1.md`, in Vietnamese, written when NookBar was still called Furl) and the draft's feature tracking table, whose `file:///` links point at the old folder. A new product spec will replace them in `docs/specs/`. |
| `draft-2026-11/*.draft.md` | `AGENTS.md`, `README.md` and `CHANGELOG.md` as the draft left them, renamed so that no agent runtime loads them as instructions. |
| `prototype/`, `resources/`, `tests/`, `Makefile` | The first prototype (2026-10-21), described below. |

## First prototype (2026-10-21)

These files are the first prototype of Furl, written before the Xcode project existed. Nothing builds them and new code does not copy from them: read them for intent, formulas and edge cases, and implement from the [spec](draft-2026-11/docs/specs/furl-v1.md) and Apple's documentation (ADR-WS-2026-10-22-001).

| Path | What it is |
| --- | --- |
| `prototype/` | One Swift file per spec component, compiled as a single flat module in Swift 5 language mode. |
| `resources/` | The prototype's `Info.plist`, entitlements and AppleScript dictionary (`Furl.sdef`). |
| `tests/MockFurlTest.swift` | The mock test runner the prototype Makefile compiled with the prototype code. |
| `Makefile` | The script that typechecked the prototype code and packed `Furl-1.0.0.dmg`. Its paths point at the old layout and it is not maintained. |

### Where each part goes in the project

| Prototype files | New home |
| --- | --- |
| `LayoutEngine`, `LayoutDiffEngine`, `TriggerEngine`, `ProfileManager`, `SpacersAndGroupsManager`, `FuzzyMatcher` | `FurlCore`: models and pure rules, tested directly |
| `WindowServerBridge`, `AccessibilityIndexer`, `AXMenuBarElementResolver`, `GlobalEventTapMonitor`, `MouseDragSimulator`, `ClickDelegator`, `GlobalHotKeyManager`, `ScreenScraperService`, `SystemPreferencesWriter`, `GlobalSpacingManager`, `PermissionManager` | `FurlPlatform`, behind FurlCore protocols; private calls in one adapter |
| `StatusItemCoordinator`, `SecondaryBar*`, `QuickSearch*`, `MenuBarOverlay*`, `StyleRenderer`, `MenuBarAnimationEngine`, `MenuBarArrangementView`, `PreferencesViewModel` | `FurlUI` |
| `TahoeXPCProtocol`, `TahoeXPCService`, `TahoeXPCClient` | `FurlScannerInterface`, the `FurlScanner` service and its client in `FurlPlatform` |
| `PersistenceManager`, `ICloudSyncService`, `SafetyRecoveryManager`, `LoggerService` | a `FurlStorage` module |
| `URLSchemeRouter`, `FurlScriptingCommands`, `FurlAppIntents`, `resources/Furl.sdef` | a `FurlAutomation` module; the scripting dictionary moves into the app target |
| `FurlApp`, `AppDelegate`, `AppConfiguration`, `LaunchAtLoginManager` | the app target and its composition root |

### Known differences

- The prototype uses the bundle ID `com.lucasvulabs.furl`; the app is `com.lucasvu-labs.furl` (ADR-WS-2026-10-22-002).
- In Swift 6 language mode the prototype code does not typecheck (`AXMenuBarElementResolver.swift`), and its layers call each other in cycles that separate modules reject.
