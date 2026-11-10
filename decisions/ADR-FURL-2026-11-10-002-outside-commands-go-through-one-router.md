---
id: ADR-FURL-2026-11-10-002
status: accepted
date: 2026-11-10
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarUI/CommandRouter.swift", "NookBarKit/Sources/NookBarCore/CommandResults.swift", "NookBarKit/Sources/NookBarCore/Commands.swift", "NookBar/NookBarScripting.swift", "NookBar/CommandIntents.swift", "NookBar/CommandBridge.swift", "NookBar/NookBar.sdef", "NookBar/Info.plist", "NookBar/AppDelegate.swift", "NookBar/NookBarRuntime.swift"]
supersedes: []
superseded-by:
refs: [SPEC-FURL-2026-11-10-003, AUTO-01, AUTO-02, AUTO-03, AUTO-04, AUTO-05, AUTO-06, AUTO-07, AUTO-08, ADR-FURL-2026-10-22-004, ADR-FURL-2026-11-09-001, ADR-FURL-2026-11-08-003, ADR-FURL-2026-11-09-002, "owner's standing word of 2026-11-08 and 2026-11-10: 'làm hết các slice 1 lần đi em', no option cards (Q1 to Q6 of SPEC-FURL-2026-11-10-003)", "owner option card 2026-11-10: 'Chấp nhận cả ba' for ADR-FURL-2026-11-09-002, ADR-FURL-2026-11-10-001 and ADR-FURL-2026-11-10-002"]
---

# AppleScript, Shortcuts and nookbar:// links go through one command router that runs a closed set of commands

## Rule

Run every command from AppleScript, Shortcuts, a `nookbar://` link or Settings › Rules' Run through `CommandRouter`: only the closed set of `Command`, only through existing paths. Hold up to 16 until the launch's scan ends. Log kind, source and result, never a name or a link's text.

## Context

Slice 12 (SPEC-FURL-2026-11-10-003) opens NookBar to three outside callers at once: an AppleScript dictionary, App Intents for Shortcuts and a URL scheme. Each could reach NookBar's controllers on its own, and each would then hold its own copy of what an outside caller may do (AUTO-06: never remove items, edit, approve or run a rule's command, or export data), its own wait for the launch to end and its own log. A command can also come before NookBar is ready, when macOS opens NookBar for a link or an intent.

## Decision

- `Command` and `NameMatch` (NookBarCore, slice 1) stay the closed set and the name rule. `CommandResult` and `CommandFailure` (NookBarCore) carry the outcome, with the click's or the switch's typed reason; AppleScript ends a failure with -1728 when nothing matches and -10000 otherwise.
- `CommandRouter` (NookBarUI, main actor) is the only entrance. The composition root gives it each path: the icon's click path for toggle, `ZonesController.hideItems()`, the rules' hold for show, the secondary bar, Quick Search, Settings, `ProfilesController` with the new source `automation` (whose refusal opens no window, since the caller gets it) and Quick Search's delegated click.
- Before the launch's scan ends the router holds up to 16 commands in order and runs each once when ready; later ones end at once with `notReady`.
- The app target holds the entrances only: `NookBar.sdef` and five `NSScriptCommand` classes, four App Intents with an item intent and App Shortcuts, and `application(_:open:)` for links (ADR-FURL-2026-10-22-004). `CommandBridge` holds the router from the first command on.

## Rejected alternatives

- Each entrance calling the controllers itself: three copies of AUTO-06's closed set, three waits for the launch and three logs.
- A module `NookBarAutomation`: ADR-FURL-2026-10-22-004 keeps App Intents in the app target, and the router needs only NookBarUI's controllers.
- Dropping commands that come before NookBar is ready: a link or an intent that launches NookBar would do nothing.

## Consequences

- A new outside command means a new `Command` case and one path in the router; nothing else can reach the controllers from outside.
- Error messages may repeat the name the caller gave; the log never holds it.
- Settings › Rules' Run now logs `Command <kind> from settings: <result>` instead of slice 9's line.

## Confirmation

`CommandRouterTests` (paths, holding, dropping, names kept out of the log, sources), `CommandResultTests`, `CommandBoundaryTests` (no file of the router or its entrances names a path outside the closed set), and `make sign-check CONFIG=Release` (the URL scheme, AppleScript's keys, the sdef against its DTD, the App Intents metadata).

## Revisit when

An outside caller needs a command outside the closed set, or macOS changes how it delivers Apple Events, intents or links to an agent app.
