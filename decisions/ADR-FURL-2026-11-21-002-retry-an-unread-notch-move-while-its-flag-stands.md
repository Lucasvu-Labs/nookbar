---
id: ADR-FURL-2026-11-21-002
status: accepted
date: 2026-11-21
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarCore/ScanSchedule.swift", "NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarPlatform/DragGuard.swift", "NookBar/NookBarRuntime.swift", "NookBarKit/Tests/NookBarUITests/NotchRunTests.swift", "NookBarKit/Tests/NookBarUITests/LayoutControllerTests.swift", "NookBarKit/Tests/NookBarUITests/LayoutFakes.swift", "NookBarKit/Tests/NookBarCoreTests/ScanScheduleTests.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md"]
supersedes: []
superseded-by:
refs: ["owner option cards 2026-11-21: Sửa luôn, Thử lại lần dời tai thỏ (Recommended), Thử tiếp, tối đa 3 lượt (Recommended)", SPEC-FURL-2026-11-21-006, SPEC-FURL-2026-11-18-006, SPEC-FURL-2026-11-20-003, HIDE-08, HIDE-22, HIDE-24, SCAN-08, ADR-FURL-2026-11-08-003]
---

# Retry a notch move left unread while the flag it set stands

## Rule

Retry a notch run that dragged and then had no reading NookBar trusts while only the unsettled flag it set holds moves, under the same profile, at most three runs an item a session. Clear the flag only when the retry leaves the bar matching the saved layout. Retry nothing else.

## Context

- **What happened.** On 2026-11-21 the installed copy (6aedae6) dragged an item out from under the MacBook's notch at 15:03:50.004. At 15:03:50.053 the owner swiped to another Space with the trackpad (Dock: `SpaceSwapSystemGesture`), and the LG's menu bar, the main display's, hid for more than 10 s.
  - The run's readings after the drop held 3 system items and none of NookBar's, so its second pass failed `controls-missing`. NookBar marked the layout unsettled, logging "NookBar's drags left the menu bar away from the saved layout", although it had never seen the bar.
  - The Dock then logged 27 more Space swipes before that copy quit at 15:36:36, and NookBar scanned after none of them.
  - The flag outlived the relaunch at 16:36. HIDE-08 says nothing moves while the layout is unsettled, so every notch move was held ("not moving 2 items: unsettled"), and no layout was saved.
- **Why waiting alone does not help.** SPEC-FURL-2026-11-21-006 R1 makes a run that drags wait for a hidden main menu bar, sharing Mission Control's 10 s. A full-screen Space can hide the bar for minutes, though, and a run cannot hold every zone shown that long. Past the wait the run must leave the layout unsettled (INV3 of SPEC-FURL-2026-11-18-006).
- **The owner's choice, 2026-11-21:** "Thử lại lần dời tai thỏ (Recommended)", over "Chỉ chờ thanh menu".

## Decision

- **What is remembered.** A notch run that dragged and then ended with no reading NookBar trusts is remembered in memory with the profile in use. Its reason must be a hidden main menu bar or Mission Control past the run's wait, not Stop or quitting. A run whose drags only repaired NookBar's own controls sets no flag, so it is not remembered.
  - Such a run, and one refused before the zones show, counts as one of its items' three runs a session (R10 of SPEC-FURL-2026-11-20-003).
- **The retry.** At the next reading with the main menu bar on screen and NookBar's icon in it, `checkNotch` runs the remembered move again. It does so only while the unsettled flag is the one hold on notch moves and the profile in use is still the one remembered.
  - The retry comes before the count of items under the notch, since the drop NookBar could not check may already have put them in Hidden. Then the retry ends `done` with no drag.
  - One retry is queued at a time. A retry that does not finish (refused, unread or short of its target), except by Stop or quitting, is kept for a later reading while its items have runs left. This was the owner's card of 2026-11-21, "Thử tiếp, tối đa 3 lượt (Recommended)", after the review found that the bar hiding again right as it came back would otherwise drop the retry.
  - The same check decides both whether `checkNotch` retries and whether a Space change asks for a reading: a retry waiting, the setting on, a display with a notch, only the flag holding moves, and the same profile.
- **Clearing the flag.** A retry that ends `done` saves the items first in Hidden, as any notch run does. If its last reading is full and matches the saved layout, which now holds the move, the flag clears (`resumed matched`). HIDE-22's rule stays literally true: the bar matches the profile again.
- **When the remembered move is dropped.** Clearing the flag in any way drops it, and so does an import that replaces the profiles. A change of profile makes it inert. Stop stays final for the items' tries (PROF-07).
- **A reading after a Space change.** While a move waits to be retried, a Space change makes NookBar look again after `DragSafety.spaceSettle` (1 s). If the main menu bar shows, it asks for one `space-changed` scan. A newer change replaces the look. A paused scan schedule starts nothing, and no timer scans (SCAN-08).
- **Logs.** A run left unread now logs "Layout marked unsettled: NookBar could not read the menu bar after its drags", for Mission Control too. A wait for the bar logs "Waited N ms for the main menu bar to show before reading it".

## Rejected alternatives

- **Clear the flag at the next full reading that matches the saved layout or the run's target.** This was the first proposal. A full reading needs every zone shown, and at rest Hidden and Always Hidden are collapsed. No scan happens when the bar comes back. Matching the target of a Clean Setup, Focus Mode or switch run could also write that layout into the profile in use.
- **Only wait longer for the bar.** A full-screen Space or video can hide it for minutes, and a run holds every zone shown while it waits.
- **Keep the remembered move in `settings.json`.** That is a schema change to versioned data (ADR-FURL-2026-11-06-002) for a rare case. After a relaunch, the owner's Keep This Layout or Restore clears the flag.
- **Show every zone for a moment to read the bar fully whenever it comes back.** That would flash Hidden and Always Hidden on each return. The retry run shows them only when there is a move to finish.
- **Scan on a timer while the bar is hidden.** SCAN-08 allows events only.

## Consequences

- A notch move can now run while the layout is unsettled, but only as this retry; recording, a locked profile, a mode and a missing Accessibility grant still hold it.
- After a relaunch, a flag that an unread move left stays until Keep This Layout or Restore. The owner's file from 2026-11-21 needs that once.
- A bar that hides with no Space change, as auto-hide in a full-screen Space does, is read again only at the next scan from another event.

## Confirmation

- `NotchRunTests`: R2.a-f and R3.a-c of SPEC-FURL-2026-11-21-006. They cover the retry and the cleared flag, the refused run that is tried again, Stop, an import, Clean Setup, three runs, and the Space-change reading.
- `LayoutControllerTests`: R1.a-f, the wait for a hidden bar. `ScanScheduleTests`: the `space-changed` scan.
- The breadcrumb in `LayoutController.checkNotch`, and the independent review of the change.

## Revisit when

- macOS keeps the main menu bar's window on screen in full-screen Spaces, or Accessibility lists status items while it is hidden.
- The owner wants a remembered move to survive a relaunch.
- A retry is seen moving an item the owner placed by hand while the flag stood.
