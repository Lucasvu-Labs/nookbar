---
id: ADR-FURL-2026-10-22-004
status: accepted
date: 2026-10-22
decision-makers: [owner]
scope: ["NookBar/NookBarScripting.swift", "NookBar/NookBarIntents.swift", "NookBar/CommandIntents.swift", "NookBar/NookBar.sdef", "NookBarKit/Sources/NookBarCore/Commands.swift"]
supersedes: []
superseded-by:
refs: ["owner option card 2026-10-22: Giữ trong app target (Khuyên dùng)", docs/plans/2026-10-22-purgr-furl-port.md]
---

# AppleScript commands and App Intents live in the app target; nookbar:// parsing lives in FurlCore

## Rule

Keep NookBar's AppleScript commands, `NookBar.sdef` and App Intents in the app target next to the composition root, and keep `nookbar://` parsing and name matching in tested package code. Do not add a FurlAutomation module unless this record is superseded.

## Context

The approved port plan sketched a `FurlAutomation` module for the URL scheme, AppleScript and App Intents. AppleScript command classes are found by name through the app's scripting dictionary, and App Intents in a Swift package need an `AppIntentsPackage` setup whose support for macOS 14 Shortcuts would need its own check. Both need the composition root's model. Purgr already keeps its Shortcuts actions in its app target.

## Decision

- `NookBar/FurlScripting.swift` and `NookBar/NookBar.sdef` hold the AppleScript commands, and `NookBar/FurlIntents.swift` holds the Shortcuts actions and the Focus filter. All of them only call `FurlModel`.
- `FurlCommand` (FurlCore) parses `nookbar://` links. `FurlModel.match` (FurlUI) decides which item or profile a name means. Both are unit-tested.

## Rejected alternatives

- A `FurlAutomation` module, as the plan sketched: more setup for thin glue, and the App Intents package support would need its own check against Shortcuts on macOS 14.

## Consequences

- The scripting and intent glue has no unit tests; what it calls does.

## Confirmation

The `nookbar://` link test in the "Settings and commands" suite (`FurlCoreTests/BehaviourTests.swift`) and `FurlModelTests.names` (name matching); review keeps the glue thin.

## Revisit when

The glue grows logic of its own, or another surface (a command-line tool, a widget) needs the same commands.
