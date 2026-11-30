---
id: ADR-FURL-2026-10-22-004
status: accepted
date: 2026-10-22
decision-makers: [owner]
scope: ["NookBar/NookBarScripting.swift", "NookBar/NookBarIntents.swift", "NookBar/CommandIntents.swift", "NookBar/NookBar.sdef", "NookBarKit/Sources/NookBarCore/Commands.swift"]
supersedes: []
superseded-by:
refs: ["owner option card 2026-10-22: Giữ trong app target (Khuyên dùng)", "2026-10-22 app-target automation plan"]
---

# AppleScript commands and App Intents live in the app target; nookbar:// parsing lives in NookBarCore

## Rule

Keep NookBar's AppleScript commands, `NookBar.sdef` and App Intents in the app target next to the composition root, and keep `nookbar://` parsing and name matching in tested package code. Do not add a NookBarAutomation module unless this record is superseded.

## Context

The approved port plan sketched a `NookBarAutomation` module for the URL scheme, AppleScript and App Intents. AppleScript command classes are found by name through the app's scripting dictionary, and App Intents in a Swift package need an `AppIntentsPackage` setup whose support for macOS 14 Shortcuts would need its own check. Both need the composition root's model. Purgr already keeps its Shortcuts actions in its app target.

## Decision

- `NookBar/NookBarScripting.swift` and `NookBar/NookBar.sdef` hold the AppleScript commands, and `NookBar/NookBarIntents.swift` holds the Shortcuts actions and the Focus filter. All of them only call `NookBarModel`.
- `NookBarCommand` (NookBarCore) parses `nookbar://` links. `NookBarModel.match` (NookBarUI) decides which item or profile a name means. Both are unit-tested.

## Rejected alternatives

- A `NookBarAutomation` module, as the plan sketched: more setup for thin glue, and the App Intents package support would need its own check against Shortcuts on macOS 14.

## Consequences

- The scripting and intent glue has no unit tests; what it calls does.

## Confirmation

The `nookbar://` link test in the "Settings and commands" suite (`NookBarCoreTests/BehaviourTests.swift`) and `NookBarModelTests.names` (name matching); review keeps the glue thin.

## Revisit when

The glue grows logic of its own, or another surface (a command-line tool, a widget) needs the same commands.
