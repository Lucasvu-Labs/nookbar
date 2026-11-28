---
id: ADR-FURL-2026-11-24-003
status: superseded
date: 2026-11-24
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/PressShield.swift", "NookBarKit/Sources/NookBarUI/PressShieldController.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBar/NookBarRuntime.swift", "NookBarKit/Tests/NookBarCoreTests/PressShieldTests.swift", "NookBarKit/Tests/NookBarCoreTests/HiddenFillerTests.swift"]
supersedes: [ADR-FURL-2026-11-24-001]
superseded-by: ADR-FURL-2026-11-26-006
refs: ["owner option card 2026-11-24: Duyệt, đo T0 trước (Recommended)", SPEC-FURL-2026-11-24-004, ADR-FURL-2026-11-24-001, ADR-FURL-2026-11-24-002, "owner's go on 2026-11-24, after the measurement: Làm cửa sổ chắn", "owner option card 2026-11-24: Duyệt, nới 4 pt và tự kiểm tra", SPEC-FURL-2026-11-24-002, SPEC-FURL-2026-11-24-001, ADR-FURL-2026-11-10-001, HIDE-03, HIDE-35]
---

# Press shields above the menu bar over NookBar's long item and the filler beside it

## Rule

Keep macOS's pressed capsule off NookBar's collapsed stretch with press shields: clear, click-taking, never-key panels one level above the main menu, over each long, drawn item not set aside and Hidden's filler beside it; the leftmost reaches 4 pt left while one pair item shows. Never paint in them.

## Context

NookBar collapses a zone with a pair of long status items (ADR-FURL-2026-11-24-002): the pair's right item, 700 pt long on the owner's displays, stays drawn beside the icon and is the empty stretch of HIDE-03. On macOS 27.2.1, while the mouse is held on a status item, macOS draws a grey rounded capsule over the item's whole window, so a press on the stretch greyed 716 pt of the menu bar until the release. On 2026-11-24 the owner asked for that to go.

Three changes to the item itself were tried in a Debug build on the 2560 pt display, and the owner still saw the capsule with each (SPEC-FURL-2026-11-24-001, abandoned): the item's button disabled (Accessibility read `enabled=false`), the item's window ignoring the mouse, and a subview swallowing `mouseDown` (its log showed the press arriving, the button not highlighted). macOS draws the capsule itself, whatever the item's button does.

A measurement then laid a click-taking, non-activating panel of another process over the stretch. Fifteen presses landed on it and no capsule was drawn, at the pop-up menu level and one level above the main menu. Asked which window a press at the stretch's middle would hit (`NSWindow.windowNumber(at:belowWindowWithWindowNumber:)`), the window server named the panel when it was fully transparent with `ignoresMouseEvents` set to false at the main menu level plus one, and the menu bar's window when the panel left `ignoresMouseEvents` untouched or sat at the main menu level. A press on the 7 pt at each end of the item that the panel did not cover still drew the capsule: the panel covered the Accessibility frame, and the window is 16 pt longer than the item's length.

With NookBar's own shield over the window, held presses posted at chosen points showed where macOS takes a press as the item's: 3 pt inside the window's left edge drew no capsule; 2 pt and 3 pt left of that edge greyed the whole item; 4 pt and 5 pt left of it did not. MenuBarAgent's « sat 7 pt left of the window, so macOS gives the item half of that gap, 3.5 pt. The owner then agreed to let the shield reach 4 pt left of the window.

Since ADR-FURL-2026-11-24-002 the Hidden zone has a filler between its divider and its extension. While Hidden is collapsed its window, 16 to 416 pt wide, is drawn against the extension's left edge and is part of the same empty stretch: a status item like the others, so a press on it would draw the capsule over it, and the shield that reached 4 pt left of the extension would end in the middle of the stretch.

## Decision

`PressShield.rects` (NookBarCore) gives one shield per divider or extension that is longer than a shown zone makes it (9 pt), on, drawn, placed and not set aside by the last check, while NookBar's items are placed and no change of the zones is under way. The Hidden zone's filler gets a shield of its own, whatever its length, 0 pt included, while it is on, drawn, placed, not set aside, and its window ends within 2 pt of the left edge of an extension that has a shield: from the filler's left edge to where the extension's shield begins, on that extension's bar. A shield covers the item's window across the menu bar's height on the display whose bar holds the window's right end, and ends at the left edge of NookBar's icon when the icon is drawn on that bar; while the icon is drawn, an item on another bar than the icon's, or one the icon is not right of, gets none, since macOS moves NookBar's windows between bars one after another. On the bar of a display narrower than the widest, the longer item of an uneven pair gets none, set aside yet or not: that bar keeps it at an old place and never lays it out. While one divider or extension is drawn long on a bar, the leftmost shield there, the filler's when it has one, reaches 4 pt further left (`PressShield.reach`), which covers the 3.5 pt macOS takes as the item's and stops 3 pt short of the «; a filler never counts as another long item. With a second long divider or extension drawn there, each shield keeps to its own window, since something may then be in view on its left.

`PressShieldController` (NookBarUI) lays each shield in a `PressShieldPanel`: borderless, non-activating, fully transparent, never key or main, in every Space, with no full-screen role, at the main menu level plus one, with `ignoresMouseEvents` set to false on purpose. Its view takes every mouse button and does nothing; NookBar's pointer gestures still see the events through `PointerRevealController`'s monitors. `ZonesController` tells the controller whenever its items are placed, a change begins or ends, or an item's window moves or is covered, also under a held mouse button, and gives it the set-aside items from the check's pure rule on the frames as they are; NookBar closes the shields before it removes its items.

## Rejected alternatives

- One shield over the filler and the extension together: each shield follows one item's window, so a filler that leaves its place, or a check that sets an item aside, takes only its own shield down.
- No shield over a filler at 0 pt: its 16 pt window still takes a press as a status item's.
- Disable the long item's button, make its window ignore the mouse, or swallow the press in a subview: measured, the capsule still draws.
- A shield at the main menu level, as the style overlays are (ADR-FURL-2026-11-10-001): the Window Server's Menubar window is in front of it, so it never gets the press.
- Leave `ignoresMouseEvents` untouched on a transparent panel: presses fall through its transparent pixels.
- Paint over the capsule: a paint in front of the bar hides what the bar draws, and the capsule is drawn by macOS.
- An event tap that drops presses over the stretch: it sits in every app's input path, and macOS disables a tap that answers late.
- Shield the stretch on the bar of a display NookBar's windows are not on: NookBar has no frame for its items there, and a shield laid by estimate could take presses meant for another app's item.

## Consequences

- A press on the stretch never greys it on the display in use. On another display's bar, in a full-screen Space, with a menu bar that hides itself, and for a long item set aside on a narrower bar, the capsule may still draw.
- A ⌘-drag that starts on the stretch no longer moves NookBar's long item. NookBar's own drags, and the tip to ⌘-drag its items back, apply while every zone shows, when no shield is up.
- NookBar owns one more kind of window near the menu bar. It is not at the main menu level, so the style's count of NookBar's windows there and smoke's check after `kill -9` do not see it, and menu detection leaves out NookBar's own windows.
- macOS's « is left of the stretch and is not covered: the shield's reach ends 3 pt short of it.
- With the filler in place the stretch has two shields, logged as "Press shield: on over hidden-filler at x …; hidden-extension at x …". A press on the filler's window was not measured apart from the extension's before the owner's check of SPEC-FURL-2026-11-24-004.
- ADR-FURL-2026-11-24-001 becomes `superseded`, and every citation of it moves here.
- While macOS has dropped a pair's left item and NookBar has not yet lowered its length, another app's item may sit against the lone long item, and the reach then takes the 4 pt at that item's right edge until the next change.

## Confirmation

`PressShieldTests` pin the rule on frames as AppKit reported them, with a negative test per guard, and `HiddenFillerTests` the filler's shield and where the reach goes (R7 of SPEC-FURL-2026-11-24-004). `PressShieldControllerTests` pin the panel's kind and that the shields follow the facts. On the real menu bar, the owner's checks of 2026-11-24 asked the window server which window a press would hit, held the mouse at chosen points with the bar recorded, and read NookBar's `Press shield:` log lines; the owner's check T9 of SPEC-FURL-2026-11-24-004 presses on the filler's part of the stretch.

## Revisit when

macOS stops drawing the capsule for a press on a status item, or gives an item a way to opt out; NookBar no longer collapses with a long drawn item; the shield must also cover a bar NookBar's windows are not on; or a macOS release puts the Menubar window above the main menu level plus one.
