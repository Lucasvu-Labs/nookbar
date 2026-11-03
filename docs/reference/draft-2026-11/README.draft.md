<p align="center"><img src="docs/brand/furl-icon-1024.png" width="128" alt="NookBar app icon"></p>

# NookBar

A native macOS menu bar manager. NookBar lets you choose which menu bar icons always show, which move into a secondary bar and which stay hidden, with quick search, hotkeys, automatic rules and menu bar styling.

Status: first version, not released yet. The features in the [spec](docs/specs/furl-v1.md) are built, except the compatibility hiding mode, automatic updates and iCloud sync; [CHANGELOG.md](CHANGELOG.md) lists what is there. Decisions are in [DECISIONS.md](DECISIONS.md).

NookBar needs Accessibility access to name, move and click other apps' items, and Screen Recording access for pictures of hidden items. Hiding and showing work without either. If another menu bar manager runs, quit it first: new items, NookBar's included, appear at the far left, where its hidden section may cover them.

## Build

You need Xcode 26 or later on macOS 26. The app itself runs on macOS 14 and later.

- Open `NookBar.xcodeproj` and run the **NookBar** scheme, or run `make run`.
- `make test` runs the tests, `make lint` checks formatting, `make help` lists the rest.

Local builds are signed to run on this Mac only. Releases are signed with Developer ID and notarized.

## Layout

| Path | Contents |
| --- | --- |
| `NookBar/` | App target: entry point, composition root, AppleScript and Shortcuts, entitlements, assets and the app icon |
| `NookBarScanner/` | XPC service that runs Accessibility scans outside the app |
| `NookBarKit/` | Swift package: `NookBarCore`, `NookBarStorage`, `NookBarPlatform`, `NookBarUI`, `NookBarScannerInterface` and their tests |
| `docs/specs/` | Product and engineering spec |
| `docs/reference/` | The first prototype, kept for reading |
| `docs/brand/` | Logo and icon files |
