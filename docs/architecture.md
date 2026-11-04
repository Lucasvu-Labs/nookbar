# Architecture

NookBar is two processes built from one Xcode project and one local Swift package ([ADR-FURL-2026-11-03-003](../decisions/ADR-FURL-2026-11-03-003-project-layout-signing-and-tooling.md)). This page describes the skeleton; each feature that returns adds its part here.

## Processes

| Process | Target | What it does |
| --- | --- | --- |
| NookBar | `NookBar` (app, `LSUIElement`) | The menu bar agent: status item, menus and Settings. No Dock icon and no window at launch. |
| NookBarScanner | `NookBarScanner` (XPC service in `Contents/XPCServices`) | Work that may hang, such as Accessibility scans, so that it cannot freeze the app. Today it only answers with its version. |

Launchd starts NookBarScanner on the app's first connection and lets only the app that embeds it connect. The app asks for its version at launch through `ScannerClient`, which fails with `ScannerError.timedOut` after 2 seconds or `ScannerError.unavailable` when the connection breaks, and the app keeps running either way.

## Modules

| Module | Depends on | Holds |
| --- | --- | --- |
| `NookBarCore` | Foundation | Values, pure rules and the ports: `CopyElection`, `InterfaceLanguage`, `LanguagePreferenceStoring`, `AppRestarting`, `ScannerConnecting` |
| `NookBarPlatform` | Core, ScannerInterface | macOS adapters behind the ports: `SingleCopyLaunch`, `ReopenRequests`, `DefaultsLanguageStore`, `AppRestarter`, `ScannerClient`, `TerminationSignal`, `NookBarLog` |
| `NookBarUI` | Core | The status item (`StatusItemController`), the main menu, Settings (`SettingsWindowController`, `GeneralPane`, `LanguageModel`) and its String Catalog; main actor by default |
| `NookBarScannerInterface` | Foundation | The XPC contract `NookBarScannerProtocol` and the service name |

Storage and other layers join as modules when their first code arrives. `Package.swift` enforces the dependency rule: NookBarUI lists only NookBarCore, so `import NookBarPlatform` there does not build, and `UIBoundaryTests` fails when NookBarUI's sources call a system service directly (Accessibility, events, the window server, processes, XPC, distributed notifications, the app's defaults).

## Composition root

`NookBar/NookBarRuntime.swift` is the only place that sees NookBarPlatform and NookBarUI together. It builds the adapters, hands them to the UI as NookBarCore ports, installs the main menu and the status item, listens for reopen requests and SIGTERM, and asks NookBarScanner for its version.

`AppDelegate.main()` runs the single-copy check before anything else (ADR-WS-2026-10-23-001). `SingleCopyLaunch` lists the live copies with NookBar's bundle identifier (a copy whose process ended, or a zombie, does not count) and `CopyElection` keeps the copy that started first, the lower process ID on a tie. A later copy brings the earlier one forward, posts the distributed notification `com.lucasvu-labs.nookbar.reopen` with that copy's process ID as its object, and exits with status 0 before it creates its status item; the earlier copy opens Settings. Debug builds started with `-NookBarSecondCopy YES` skip the check.

## Language

Settings › General › Language offers Same as macOS, English and Tiếng Việt, each named in its own language (ADR-WS-2026-10-22-004). `DefaultsLanguageStore` writes `AppleLanguages` to NookBar's own defaults domain, or removes it for Same as macOS, and reads that domain alone, never the global value macOS keeps. After a change NookBar asks whether to restart: `AppRestarter` starts a fixed `/bin/sh` script that waits up to about 30 seconds for this process to end and then opens the bundle with `open -n`; NookBar then quits the normal way. Later leaves a note and a Restart Now button in Settings. Debug builds started with `-NookBarRestartAfterLaunch YES` press Restart Now once launching has finished, so that `make smoke` checks the whole restart without a click and without writing a language.

## Logging and data

`NookBarLog` logs under the subsystem `com.lucasvu-labs.nookbar`, with the categories `app` and `scanner` (`make logs`). The skeleton keeps only `AppleLanguages` and the status item's position in its defaults, and writes no files.

## Private APIs

None in the product yet. When menu bar management returns, each private macOS call (window server, private frameworks or selectors) goes behind one adapter in NookBarPlatform with a public-API fallback and is listed in the spec, because any macOS release can change it. The one exception is S0's probe of the macOS 27 concealer, which loads MenuBarClientCore in `NookBar/Probes/ProbeConcealer.swift`: the owner allowed it for S0 only, and Release builds have none of it.

## Tests

Swift Testing in `NookBarCoreTests`, `NookBarPlatformTests` and `NookBarUITests`, run through the NookBar scheme (`make test`) or SwiftPM (`make package-test`). Tests use fakes, a defaults suite of their own and anonymous XPC listeners; they never touch NookBar's real defaults, data or other apps. `StringCatalogTests` checks that every interface string has a reviewed Vietnamese translation, and `make smoke` checks the running Debug build.

`make snapshots` starts the Debug build with `-NookBarSnapshots <folder>`, once with `-AppleLanguages (en)` and once with `(vi)`. `AppDelegate` then hands over to `NookBarSnapshots` in the app target instead of building the runtime: no status item and no single-copy check, and a language store in memory, so NookBar's defaults stay as they were (the script compares them). `Snapshots` in NookBarUI shows each Settings window state for a moment near the bottom-left corner of the screen, since a grouped Form draws nothing off screen, saves it as a PNG with `cacheDisplay`, and writes its text: the title, tabs, buttons and text fields that AppKit draws, which covers the Liquid Glass labels the PNG leaves out. The menus are written as text with their key equivalents. Both are Debug-only.

`make probes` measures the S0 gates of `docs/specs/nookbar-v1.md` on this Mac. `scripts/probes.sh` stops with exit 2 unless no other NookBar runs, Bartender is not running, the Debug build has Accessibility and Screen Recording, and the main display's menu bar is on screen with another app's item on it: a full-screen video takes the Window Server's Menubar window of that display off screen, while Accessibility keeps listing the items. It then opens the Debug build through Launch Services with `-NookBarProbes <folder>`, so that macOS checks NookBar's own permissions. `AppDelegate` hands over to `NookBarProbes` in `NookBar/Probes/` (Debug only), which skips the single-copy check and runs each gate's probe in turn. A probe drags, clicks or kills only its own status items and those of a helper process: the same executable, started with `-NookBarProbeHelper YES` and driven over stdin. Every mouse event but the move that returns the pointer first passes `ProbeGuard`, which allows only events that start inside one of those items and stay on a menu bar, and passes it again just before a button goes down; G8's key presses go out only after their hotkey registered, and reach the frontmost app; every event carries `SyntheticEvent.tag`. Each probe writes `build/probes/<gate>.json` and undoes its items, helper and windows before the next one. At the end the run compares other apps' items with their frames before it, removes the defaults keys AppKit added, and writes `restore.json`.
