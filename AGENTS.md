# NookBar agent instructions

NookBar's identity on top of the owner's agent kit (shared policy, skills, roles, guard and tools). Where this file is stricter, it wins.

## Scope
- NookBar is the owner's native macOS 26+ menu bar manager: it hides, shows, arranges and styles other apps' menu bar items. Slices 1–14: its icon, zones per display, notch moves, tagged drags and clicks, profiles, Focus Mode, Clean Setup, a Focus filter, rules, the secondary bar, spacers, groups, widgets, Quick Search, keyboard navigation, shortcuts, pointer reveal, bar styles, pills, AppleScript, Shortcuts, links, spacing, Settings, welcome, Open at login, versioned data, one copy, scans and presses in NookBarScanner.
- Repo `app/` in the `nookbar` workspace (ADR-FURL-2026-11-25-003). Decisions: `ADR-FURL-*` in `decisions/` (indexed in `DECISIONS.md`); `ADR-WS` in `../../lucasvu-labs/decisions/`.
- Runtimes: Claude Code, Antigravity and Codex; never add `.codex/`, Copilot, Kiro or Gemini CLI files (ADR-FURL-2026-11-03-004). Cloud and remote sessions have no kit: follow this file alone and say so.
- It works only on this Mac: no server, database, sign-in, port or deploy. Bundle IDs `com.lucasvu-labs.nookbar` and `com.lucasvu-labs.nookbar.NookBarScanner`, outside the Mac App Store, App Sandbox off.
- Read first: `docs/*.md` (development, behavior, architecture) and `DECISIONS.md` with the records in `decisions/`. Follow every accepted decision; to break one, stop and ask the owner. The product spec is `docs/specs/nookbar-v1.md`: parity with the 2026-11 draft, its S0 feasibility gates and the slice order; each slice spec cites its requirement IDs.

## Workspace rules NookBar follows
These lucasvu-labs rules bind NookBar as restated here (ADR-FURL-2026-11-03-004):
- Layout (ADR-WS-2026-10-22-001, restated by ADR-FURL-2026-11-13-002): a committed Xcode project with synchronized folders and a shared scheme, a thin app target, a local package with one module per layer. NookBar differs in three points: macOS 26.0 instead of 14.0, the Hardened Runtime in Release only, and the PNG app icon until an Icon Composer icon exists.
- Bundle IDs (ADR-WS-2026-10-22-002): `com.lucasvu-labs.<app>`, extended by its services; never changed once a build has shipped.
- Languages (ADR-WS-2026-10-22-004): English in the code with its reviewed Vietnamese translation in the same change. Settings › General › Language offers Same as macOS, English and Tiếng Việt, writes `AppleLanguages` to NookBar's own defaults and applies it on restart.
- One copy (ADR-WS-2026-10-23-001): `AppDelegate.main()` calls `NookBarRuntime.handOverIfAnotherCopyRuns()` before anything else. A later copy brings the earlier one forward, posts the distributed notification `com.lucasvu-labs.nookbar.reopen` and exits with status 0; the earlier copy opens Settings. `CopyElection` in NookBarCore decides. Only Debug builds skip the check: with `-NookBarSecondCopy YES` (`make run-fresh SECOND=1`), or in snapshot or probe mode.
- Branches and CI (ADR-WS-2026-10-17-007): `develop` collects work through pull requests, `main` holds releases; CI runs on every push and pull request to both.

## Architecture and layers
- `NookBar.xcodeproj` targets: `NookBar`, the app (`AppDelegate` entry point; `NookBarRuntime`, the composition root and the only place that wires NookBarPlatform into NookBarUI), and `NookBarScanner`, an XPC service in `Contents/XPCServices`, the only process that reads other apps through Accessibility (ADR-FURL-2026-11-10-003).
- `NookBarKit`: `NookBarCore` (values, pure rules and the ports; Foundation only), `NookBarPlatform` (macOS adapters behind the ports, `NookBarLog`), `NookBarUI` (status item, menus and Settings; Core only; main actor by default), `NookBarScannerInterface` (the XPC contract), `NookBarStorage` (data files in the folder it is given; Core only), `NookBarScanning` (the service's Accessibility reads; only NookBarScanner links it). Other layers join as modules with their first code; a Core port arrives with its adapter (ADR-FURL-2026-11-06-003).
- NookBarUI never imports NookBarPlatform (`Package.swift` stops it) and never calls system services directly; `UIBoundaryTests` scans its sources.
- Private macOS calls (window server, private frameworks and selectors) stay behind one adapter in NookBarPlatform with a public-API fallback, each listed in the spec: any macOS release can change them. Since macOS 26 Control Center owns every status item window: never tell items apart by process, and never save a layout while items are known only by position (ADR-FURL-2026-11-28-001).
- `docs/reference/` holds the first prototype and the 2026-11 Xcode draft: read them for intent; never build, import or copy from them (ADR-FURL-2026-10-21-002, ADR-FURL-2026-11-03-001).

## Safety
- NookBar must never leave an item out of view: quitting removes its own items, and quitting, SIGTERM or a crash leaves every item shown.
- Only `EventDragger` posts events (drags, clicks), each tagged with `SyntheticEvent.tag` (HIDE-29, ADR-FURL-2026-11-08-003, ADR-FURL-2026-11-19-002). Debug and measure builds record them unless started with `-NookBarDrags post` (`make run DRAGS=post`), the owner's alone.
- A shell or AppleScript rule runs only with an approval verified for its exact text, as `zsh -f` with a fixed environment (ADR-FURL-2026-10-22-005, ADR-FURL-2026-10-22-006, ADR-FURL-2026-11-10-004).
- Agents never run `tccutil`, `killall` or `pkill`, `make reset-permissions` or `make reset-data`: they are the owner's, and `.claude/settings.json` denies them. `make kill` stops only the Debug build.
- Granting a permission is the owner's; NookBar asks only via `SystemPermissions` on Allow… (ADR-FURL-2026-11-16-001). A real Open at login needs the owner's word. Grants follow the code signature: an ad hoc Debug build loses them at every rebuild, one signed through `Config/Local.xcconfig` keeps them.
- No Keychain or credential reads (the kit guard denies them). Never change other apps' preferences or items outside a check the owner asked for.
- Tests use fakes, a defaults suite and a data folder of their own, never NookBar's real ones; only Debug and measure builds take `-NookBarDataFolder` (ADR-FURL-2026-11-06-002). `make smoke` (about 2 min) and `make measure` (about 3) run on a temporary data folder and fail if NookBar's real defaults change; `make snapshots` shows its windows for about 95 s per language and writes no defaults.
- `make probes` (Debug only) drags and clicks NookBar's own items and posts G8's key presses, which reach the frontmost app: run it only once the owner has said to keep the mouse and keyboard free, with no full-screen app on the main display. `PROBE=G6-activate` hides menu bar items for up to 3 s: ask the owner first, every time.
- When a guard denies a call, never work around it: give the owner the command in a fenced `bash` block.

## Toolchain
- Xcode 27.1 at `/Applications/Xcode.app`, CI's too (ADR-FURL-2026-11-23-001); the Makefile sets `DEVELOPER_DIR` because `xcode-select` may point at the Command Line Tools. Swift 6 language mode with `swift-tools-version: 6.2`; deployment target macOS 26.0.
- Upcoming features `NonisolatedNonsendingByDefault`, `InferIsolatedConformances` and `MemberImportVisibility` everywhere; NookBarUI and the app target default to the main actor. Warnings are errors.
- Signing (ADR-FURL-2026-11-13-002): `Config/Signing.xcconfig` signs both targets, Debug and Release, ad hoc unless the uncommitted `Config/Local.xcconfig` names the owner's Apple Development identity and team; Release is universal, Hardened Runtime on. Copy it into worktrees; never commit or print it.
- `xcrun swift-format` with `.swift-format` (`make lint` strict, `make format`). No new dependency, package, framework or tool without the owner's word.

## Coding rules
- Match the surrounding Swift. Ports in NookBarCore name a capability (`LanguagePreferenceStoring`, `ScannerConnecting`), adapters in NookBarPlatform say what they do (`DefaultsLanguageStore`, `ScannerClient`), and `NookBarRuntime` wires them into the UI.
- Interface text: English in the code, looked up with `bundle: .module` in NookBarUI; the app target's own text goes to `NookBar/Localizable.xcstrings`. Run `make strings`, then give every new key a reviewed Vietnamese translation (`translated`) in the same change.
- Log through `NookBarLog` (subsystem `com.lucasvu-labs.nookbar`); never log personal data.
- In the same change: keep `README.md` and `docs/*.md` in step, record new owner decisions in `decisions/` (`agk run decision-log check --update`), and add a `## [Unreleased]` line in `CHANGELOG.md` for every change a user can see.

## Make targets
- Build and run: `make build`, `make release`, `make dist`, `make run`, `make run-fresh` (`LANG=vi|en`, `SECOND=1`), `make kill`, `make watch`, `make clean`.
- Checks: `make test`, `make package-test`, `make test-one FILTER=x`, `make coverage`, `make lint`, `make format`, `make strings`, `make strings-in-sync`, `make strings-check`, `make ai-config-check`, `make smoke`, `make snapshots`, `make measure` (budgets in `scripts/measure-budgets.txt`) and `make lock-check`, neither in CI. `make check` = `lint` + `test` + `strings-check` + `ai-config-check`.
- Debugging: `make logs`, `make logs-recent` (`LAST=2h`), `make sign-check` (`CONFIG=Release`), `make bundle-tree`, `make probes` (`PROBE=G1,G2`). The owner's only: `make probe-grants`, `make reset-permissions`, `make reset-data`.

## Verification

| Tier | What changed | Checks |
|---|---|---|
| V0 | Docs or agent config | `make ai-config-check` for `.claude/`, `.agents/`, `.agent-kit/`, `.mcp.json`, `AGENTS.md`, `CLAUDE.md` and `decisions/` |
| V1 | One type or function, or translations | `make test-one FILTER=<Suite>` while iterating, then `make check` |
| V2 | Several files, a screen, the app target | `make check`, `make build` with zero warnings, `make smoke`, `make snapshots` when a window or menu changed |
| V3 | `Package.swift`, the Xcode project's settings, signing, entitlements and Info.plist, the XPC contract, the single-copy check, private API adapters, event posting, script rules, CI, scripts and the agent safety rules | `make check`, `make build`, `make release`, `make smoke`, `make snapshots`, `make sign-check CONFIG=Release`, `make lock-check`, and the independent review |

See the interface yourself: `make snapshots` draws each window state as `build/snapshots/<lang>/<name>.png` with a `<name>.txt` and writes the menus as text, in English and Vietnamese. Read the PNGs, and the `.txt` for labels a PNG leaves out (Liquid Glass controls). A new window, pane or state gets its picture in `NookBar/NookBarSnapshots.swift` and its files in `scripts/snapshots.sh`. Ask the owner only for what no command can show, such as granting a permission.

## Git
- Commit, push, branch, tag, merge or release only on the owner's word, every release again. A pushed tag publishes its release files. Commit subjects follow Conventional Commits.
- No `Co-Authored-By` trailer and no "Generated with" footer.

## Review, budget and reports
- Reviews follow the kit's contract plus NookBar's additions (`.agents/review/contract.md`, and `security.md` there when a change touches what it lists). On `BLOCK`, send only the delta to the same reviewer, at most two delta rounds, then ask the owner.
- Ask before any workflow or fan-out beyond the kit's budget.
- Finish in chat, in Vietnamese: changes, commands and results, review result, skipped checks, remaining risk. Repository files stay in English. No report file unless the owner asks or the approved spec lists one.

## Skills
- NookBar's skills live in `.agents/skills/`; `.claude/skills` is a relative link to it. `swift-feature`: any code change in `NookBarKit/`, `NookBar/` or `NookBarScanner/`.
- The kit supplies the rest, with NookBar's notes in `.agent-kit/references/`: `planning-workflow`, `root-cause-debugging`, `task-report` and `decision-log`.
