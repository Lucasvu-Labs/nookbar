---
id: ADR-FURL-2026-11-03-005
status: accepted
date: 2026-11-03
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarPlatform/**", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by:
refs: ["owner option card 2026-11-03: 'Spacing có ADR, HIDE-13 sau S0'", "docs/specs/nookbar-v1.md BAR-08, BAR-09, HIDE-13"]
---

# NookBar may set the system-wide spacing of menu bar items, on the user's action only

## Rule

NookBar writes `NSStatusItemSpacing` and `NSStatusItemSelectionPadding` in the global domain, for the current host, only when the user applies a spacing, through one NookBarPlatform adapter; Restore deletes both keys. No other global or app preference is written.

## Context

`AGENTS.md` "Safety" says NookBar never changes other apps' preferences or items outside a check the owner asked for. The draft's BAR-08 and BAR-09 change the gap between every app's menu bar items through two keys that Apple does not document and that every app reads from the global domain. On 2026-11-03 the owner allowed these two keys, with a restore, and left HIDE-13 until S0 shows whether dividers alone can hide items on macOS 27.

## Decision

- Only these two keys, as integers in the ranges BAR-08 states, are written, and only for the current host when the user presses Apply. Nothing writes them at launch or through a rule, a profile or an outside command.
- Restore deletes both keys from every host layer so that macOS falls back to its own defaults. NookBar never writes Apple's default values itself, and Reset all settings leaves the keys alone.
- NookBar never restarts other apps or SystemUIServer. It tells the user that apps pick up the change when they restart or after log out.
- Tests use a fake preferences store. Agents run the real adapter against the global domain only in a check the owner asks for.
- HIDE-13's Compatibility mode, which would write other apps' preferences, is not covered by this record. It waits for its own decision after the S0 spike.

## Rejected alternatives

- Leaving spacing out: NookBar would lose parity for BAR-08 and BAR-09.
- Writing the keys for every host, or restarting apps so the change shows at once: both reach further than the user asked.

## Consequences

- Every app's menu bar spacing changes after that app restarts, and Restore undoes it.
- The keys are undocumented and may stop working in a later macOS. If they do, Settings says the change has no effect.

## Confirmation

The BAR-08 and BAR-09 unit tests run on the fake store, and their slice spec checks that nothing else is written to the global domain.

## Revisit when

Apple documents or removes the keys, or the owner decides HIDE-13 after S0.
