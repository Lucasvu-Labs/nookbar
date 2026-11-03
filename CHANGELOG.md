# Changelog

All notable changes to NookBar. Format: [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/); release headings match the `vX.Y.Z` tags. Decisions behind these changes: [DECISIONS.md](DECISIONS.md).

## [Unreleased]

### Added

- NookBar's skeleton for macOS 26 and later: a menu bar agent with no Dock icon and one status item, whose menu has Settings… (⌘,) and Quit NookBar (⌘Q). Quitting, also with SIGTERM, removes the item. (ADR-FURL-2026-11-03-002, ADR-FURL-2026-11-03-003)
- Settings › General › Language: Same as macOS, English or Tiếng Việt, applied when NookBar starts again, with Restart Now or Later. Every interface string is in English and Vietnamese. (ADR-WS-2026-10-22-004)
- One copy of NookBar runs at a time: a copy opened while NookBar runs brings the running copy forward, which opens Settings, and quits. Debug builds started with `-NookBarSecondCopy YES` (`make run-fresh SECOND=1`) run anyway. (ADR-WS-2026-10-23-001)
- NookBarScanner, an XPC service inside the app that will run Accessibility scans outside it. NookBar asks it for its version at launch and keeps running when it does not answer within 2 seconds.
- The development setup of the owner's other Mac apps: `NookBar.xcodeproj` with the local NookBarKit package; Debug builds signed with this Mac's own identity when `Config/Local.xcconfig` names one, so that permissions survive rebuilds; `make check`, `make smoke`, `make snapshots` (the Settings window and the menus in English and Vietnamese, drawn without clicking through them), `make watch` and the debugging targets; CI on every push and pull request to develop and main. (ADR-FURL-2026-11-03-003)

### Changed

- NookBar starts again from a fresh skeleton. The earlier Xcode draft, the product idea spec and the first prototype are kept in `docs/reference/` as reading material, and their features return one at a time. (ADR-FURL-2026-11-03-001)
- The minimum macOS is 26 instead of 14. (ADR-FURL-2026-11-03-002 supersedes ADR-FURL-2026-10-21-001)
- The agent configuration follows clarify's: kit references, a project skill and review notes, Claude Code settings and Xcode's MCP server, checked by `make ai-config-check`; Claude Code, Antigravity and Codex load the same `AGENTS.md`. (ADR-FURL-2026-11-03-004 supersedes ADR-FURL-2026-10-29-001)
