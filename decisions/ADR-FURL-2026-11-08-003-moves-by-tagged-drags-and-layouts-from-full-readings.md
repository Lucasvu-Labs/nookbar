---
id: ADR-FURL-2026-11-08-003
status: accepted
date: 2026-11-08
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarPlatform/EventDragger.swift", "NookBarKit/Sources/NookBarPlatform/DragGuard.swift", "NookBarKit/Sources/NookBarCore/ItemDrag.swift", "NookBarKit/Sources/NookBarCore/DragSafety.swift", "NookBarKit/Sources/NookBarCore/Profiles.swift", "NookBarKit/Sources/NookBarCore/ScanSchedule.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarStorage/ProfilesFile.swift", "NookBar/NookBarRuntime.swift", "scripts/smoke.sh", "scripts/measure.sh", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by:
refs: [SPEC-FURL-2026-11-08-003, SPEC-FURL-2026-11-03-003, ADR-FURL-2026-11-08-001, HIDE-01, HIDE-07, HIDE-19, HIDE-22, HIDE-24, HIDE-25, HIDE-29, "owner's standing word of 2026-11-08: 'làm hết đi em', no option cards", "owner option card 2026-11-09: 'Chấp nhận' (Q13 of SPEC-FURL-2026-11-08-003)"]
---

# NookBar moves items with tagged ⌘-drags from one adapter, and saves layouts only from readings with every zone shown

## Rule

Post synthetic events only from EventDragger: tagged left mouse ⌘-drags, only with Accessibility and CGPreflightPostEventAccess, never from tests, and from Debug builds only with -NookBarDrags post. Save layouts only from readings with every zone shown, into profiles.json's active profile.

## Context

Slice 5 moves other apps' status items, which only a ⌘-drag does: S0 (G2) moved the helper's item with a tagged synthetic ⌘-drag of 20 moves in 120 ms, needed a drag held 300 ms while other mouse events came in, and could post only with Accessibility (`CGPreflightPostEventAccess`). Posting moves the user's pointer and presses a button, so it must never come from a test or a scripted Debug run on the owner's Mac, and never stay pressed. On 2026-11-08 a Debug copy with both zones collapsed read 12 of 15 items, 2 of NookBar's 5: Accessibility lists only the items in view, so a reading taken while a zone is collapsed misses that zone's items (finding 23). The window list showed the Dock's window at level 20 spanning the whole display at idle, so the draft's Mission Control check is always true (finding 24). Smoke then read NookBar's own items in Accessibility as 2 or 3 pt wide buttons, while AppKit's windows are their length plus 16 pt (finding 25).

## Decision

- `EventDragger` in NookBarPlatform is the one file of the shipped code that creates and posts events: left mouse events only, each tagged with `SyntheticEvent.tag`, posted only when `CGPreflightPostEventAccess` is true and NookBar's own Accessibility check says granted. A drag moves to the item's centre, checks the pointer is still there and no button is down, presses with ⌘, makes 20 moves (quick, or held 300 ms first on the second pass), releases with ⌘ and puts the pointer back. A Space change, an error or quit releases a held drag at its start, with ⌘, once.
- A drag starts at the centre of another app's item named by a stable key, never NookBar's, a system item or a locked one, and ends on a menu bar: three quarters across an item or the icon, or a quarter across the item right of a divider's pair, with NookBar's own items measured by AppKit's frames, so that no drop lands between a divider and its extension (`ItemDrag`).
- Before each drag `DragSafety` refuses Zoom, the main display's menu bar off screen, a Dock window above level 20 covering 90 % of a display, a Spotlight window, and a Space change under 1 s ago, and waits up to 2 s for an open menu or a mouse in use.
- A Debug or measure build records its drags unless started with `-NookBarDrags post`, which only the owner passes while watching (`make run DRAGS=post`, `make run-fresh DRAGS=post`): NookBar may not post, a drag that reaches the recorder is logged, Settings says the copy records, and the copy Restart Now opens keeps the mode. `make smoke` and `make measure` pass `-NookBarDrags record` as well; unit tests inject the poster, and `make snapshots` builds no runtime.
- A layout is saved into the active profile of `profiles.json` (`Everyday` first) only from a full reading, taken with every zone shown at its start and reply, complete, with no temporary key and NookBar's items in order, that HIDE-19's gate records, or from the user's Apply and Keep This Layout; the gate's settle clock counts only such readings.
- It narrows the Confirmation of ADR-FURL-2026-11-08-001: `ScanBoundaryTests` fails on an event created or posted outside `EventDragger`, and on any Accessibility action anywhere. That record's Rule, Accessibility calls into other apps only in NookBarScanner, is unchanged.

## Rejected alternatives

- Dragging other apps' items in `make smoke` on the owner's menu bar: it would move the owner's items and pointer while the owner works; the record mode keeps smoke from posting at all.
- Recording only in the copies `make smoke` and `make measure` start: `make run`, `make watch`, Xcode's ⌘R or an agent's Debug copy, which keeps Accessibility through `Config/Local.xcconfig`, would then post on the owner's Mac with nobody watching (slice 5 review, F2).
- An event tap to watch or swallow drags: it needs Input Monitoring (PERM-06).
- Moving items with Accessibility actions: status items offer no move action, and actions on other apps stay forbidden outside NookBarScanner, which only reads.
- Saving from every reading: a collapsed zone's items are not in it (finding 23).
- The draft's Mission Control check, a Dock window the size of a display above level 0: true at idle on macOS 27.2 (finding 24).
- Drop points from Accessibility frames of NookBar's own items: 2 or 3 pt wide, so a drop would land on a sliver (finding 25).

## Consequences

- A new item macOS puts in a collapsed zone waits for the next full reading: at launch, when the user shows every zone, or while NookBar arranges.
- The real drag path is checked by unit tests with an injected poster and by a check the owner watches; no script posts an event.
- A crash in the 120 to 800 ms a drag holds the button leaves it down until the next real click.
- `PermissionBoundaryTests` also refuses `CGRequestPostEventAccess` and `CGRequestListenEventAccess` anywhere.

## Confirmation

`ScanBoundaryTests` (only `EventDragger` posts, nothing acts on another app's element), `PermissionBoundaryTests`, `EventDraggerTests`, `DragSafetyTests`, `ItemDragTests`, `LayoutControllerTests` and `ScanScheduleTests`; `make smoke` fails unless every copy that added its status item logged that its drags are recorded and no copy logged a posted drag; `DragModeTests` (only `-NookBarDrags post` posts); `make sign-check CONFIG=Release` fails when the Release bundle holds the drag recorder's messages, since an optimized build keeps the name `NookBarDrags` inside its code.

## Revisit when

The owner's watched check measures Mission Control or Spotlight differently, a macOS release changes how ⌘-drags or tagged events behave, the concealer of HIDE-20 replaces drags, or the owner wants layouts recorded from readings with a zone collapsed.
