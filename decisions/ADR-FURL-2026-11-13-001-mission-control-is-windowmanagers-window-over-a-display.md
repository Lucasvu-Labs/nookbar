---
id: ADR-FURL-2026-11-13-001
status: accepted
date: 2026-11-13
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/DragSafety.swift", "NookBarKit/Sources/NookBarPlatform/DragGuard.swift", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by:
refs: [SPEC-FURL-2026-11-13-003, SPEC-FURL-2026-11-08-003, ADR-FURL-2026-11-08-003, ADR-FURL-2026-11-10-003, HIDE-24, "owner option card 2026-11-13: 'Yes, you open it' (the Mission Control probe)", "owner option card 2026-11-13: 'Approve, go ahead' (SPEC-FURL-2026-11-13-003)"]
---

# NookBar sees Mission Control by a window of WindowManager over a display

## Rule

Before a drag or a delegated click, a window of WindowManager at level 19 or above, or of the Dock above level 20, that covers at least 90 % of a display means Mission Control is open, and NookBar refuses with `missionControl`.

## Context

ADR-FURL-2026-11-08-003 took Mission Control to be a Dock window above level 20 over 90 % of a display, since at idle the Dock keeps a display-wide window at level 20 (finding 24); Mission Control had not been opened to measure it. The owner's check of 2026-11-09 opened it on the 2560 × 1440 display: the Dock's window stayed at level 20 and the main menu bar window stayed on screen, so neither check fired and a drag would have gone ahead. A read-only probe on 2026-11-13, with the owner's word, opened it twice on the built-in 1512 × 982 display and read the window list every 0.1 s: within 0.1 s WindowManager showed a window at level 19 over the whole display and one at level 14 over its top 128 pt, and both were gone 0.5 s after Mission Control closed. At idle WindowManager shows only its window at the desktop level. No notification came, and the front app, the menu bar's owner and the Dock's state did not change.

## Decision

- `DragSafety` counts Mission Control as open when a window of `com.apple.WindowManager` at level 19 (`kCGUtilityWindowLevel`) or above, or of `com.apple.dock` above level 20, covers at least 90 % of a display. `DragGuard` reads the window list as before: owners' bundles, levels and bounds, never a name, with no Screen Recording.
- It changes ADR-FURL-2026-11-08-003's Decision without editing it: the list of what `DragSafety` refuses before each drag now has this rule for Mission Control beside the Dock's. That record's Rule is unchanged.

## Rejected alternatives

- The Dock's or WindowManager's Accessibility tree: only NookBarScanner reads other apps through Accessibility (ADR-FURL-2026-11-10-003), so each drag would wait for an XPC read.
- A notification: none came when Mission Control opened or closed.
- Other apps' windows, which the window list reports scaled while Mission Control is open: it needs their frames from before, and windows change size for other reasons.
- WindowManager's 128 pt strip at level 14: App Exposé was not measured and may lack it.
- Any WindowManager window above level 0: wider than what was measured, while Stage Manager was not measured.

## Consequences

- Mission Control refuses a drag before any zone shows, and a delegated click before anything is leased.
- Should Stage Manager keep a WindowManager window at level 19 or above over a display, drags and delegated clicks are refused while it is on, and the log says `mission-control`.
- macOS 26 was not checked; the Dock's rule stays for it.

## Confirmation

`DragSafetyTests` and `DragGuardTests` with the window list of the 2026-11-13 probe, `LayoutControllerTests` refusing before any zone shows, and the owner's watched check with Mission Control open.

## Revisit when

The owner sees a refusal for Mission Control while it is closed (Stage Manager, App Exposé), or a macOS release draws Mission Control elsewhere.
