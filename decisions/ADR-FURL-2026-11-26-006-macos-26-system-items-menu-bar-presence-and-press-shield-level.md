---
id: ADR-FURL-2026-11-26-006
status: accepted
date: 2026-11-26
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/StyleGeometry.swift", "NookBarKit/Sources/NookBarCore/PressShield.swift", "NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarPlatform/MenuBarWindows.swift", "NookBarKit/Sources/NookBarUI/PressShieldController.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBar/NookBarRuntime.swift", "NookBarKit/Tests/NookBarCoreTests/PressShieldTests.swift", "NookBarKit/Tests/NookBarCoreTests/HiddenFillerTests.swift"]
supersedes: [ADR-FURL-2026-11-24-003]
superseded-by:
refs: ["owner option card A1 2026-11-26: Chuẩn hóa runtime cho macOS 26 (Tahoe) song song macOS 27", "owner option cards 2026-11-28: macOS 26 branches run only on macOS 26 and know Control Center by bundle ID (Chỉ bật trên macOS 26)", SPEC-NOOKBAR-2026-11-26-002, SPEC-FURL-2026-11-28-001, ADR-FURL-2026-11-30-001, ADR-FURL-2026-11-10-001, ADR-FURL-2026-11-24-003, ADR-FURL-2026-11-28-001, HIDE-19, HIDE-35, STYLE-09]
---

# On macOS 26 alone, Control Center's and SystemUIServer's windows count as the menu bar, and press shields sit above the status windows

## Rule

On macOS 26 only, count Control Center's and SystemUIServer's bar-high top windows, known by bundle ID, as the menu bar. Keep clear, click-taking, never-key shields over NookBar's long items and the filler, 4 pt reach, one level above the menu on 27+, above status windows on 26; never paint in them.

## Context

NookBar ships for macOS 26 and later (ADR-FURL-2026-11-30-001), and every measurement so far ran on macOS 27.2 on this Mac, where the Window Server draws each display's menu bar as a window of its own at the main menu level (24). Three checks rest on that window: whether the main menu bar is on screen (HIDE-19), which windows a style overlay must sit behind (STYLE-09, ADR-FURL-2026-11-10-001), and the press shield's level (ADR-FURL-2026-11-24-003, carried below).

On 2026-11-26 the owner asked for macOS 26 to work as well (option card A1). agy's first version assumed, without a macOS 26 Mac to read, that a transparent menu bar on macOS 26 lists no such Window Server window, that Control Center and SystemUIServer show its status items in windows of their own at the status window level (25), and that a shield at 25 would then sit among them. It told those processes by their localized names, and ran its branches on macOS 27 too, where a full-screen app's Space, which hides the Window Server's bar, could then still read as a bar on screen. The review of 2026-11-28 (SPEC-FURL-2026-11-28-001) found both, and the owner chose that macOS 26 branches run only on macOS 26 and know those processes by bundle ID.

These macOS 26 facts are assumptions, not measurements: nobody has read a macOS 26 Mac's window list.

### Carried from ADR-FURL-2026-11-24-003

NookBar collapses a zone with a pair of long status items (ADR-FURL-2026-11-24-002): the pair's right item, 700 pt long on the owner's displays, stays drawn beside the icon and is the empty stretch of HIDE-03. On macOS 27.2.1, while the mouse is held on a status item, macOS draws a grey rounded capsule over the item's whole window, so a press on the stretch greyed 716 pt of the menu bar until the release. On 2026-11-24 the owner asked for that to go.

Three changes to the item itself were tried in a Debug build on the 2560 pt display, and the owner still saw the capsule with each (SPEC-FURL-2026-11-24-001, abandoned): the item's button disabled (Accessibility read `enabled=false`), the item's window ignoring the mouse, and a subview swallowing `mouseDown` (its log showed the press arriving, the button not highlighted). macOS draws the capsule itself, whatever the item's button does.

A measurement then laid a click-taking, non-activating panel of another process over the stretch. Fifteen presses landed on it and no capsule was drawn, at the pop-up menu level and one level above the main menu. Asked which window a press at the stretch's middle would hit (`NSWindow.windowNumber(at:belowWindowWithWindowNumber:)`), the window server named the panel when it was fully transparent with `ignoresMouseEvents` set to false at the main menu level plus one, and the menu bar's window when the panel left `ignoresMouseEvents` untouched or sat at the main menu level. A press on the 7 pt at each end of the item that the panel did not cover still drew the capsule: the panel covered the Accessibility frame, and the window is 16 pt longer than the item's length.

With NookBar's own shield over the window, held presses posted at chosen points showed where macOS takes a press as the item's: 3 pt inside the window's left edge drew no capsule; 2 pt and 3 pt left of that edge greyed the whole item; 4 pt and 5 pt left of it did not. MenuBarAgent's « sat 7 pt left of the window, so macOS gives the item half of that gap, 3.5 pt. The owner then agreed to let the shield reach 4 pt left of the window.

Since ADR-FURL-2026-11-24-002 the Hidden zone has a filler between its divider and its extension. While Hidden is collapsed its window, 16 to 416 pt wide, is drawn against the extension's left edge and is part of the same empty stretch: a status item like the others, so a press on it would draw the capsule over it, and the shield that reached 4 pt left of the extension would end in the middle of the stretch.

## Decision

- **The main menu bar on screen (`MenuBarWindows.mainMenuBarShown`, `MenuBarPresence`, HIDE-19).** On macOS 27 and later the answer is the one ADR-FURL-2026-11-10-001 gave: a window of the Window Server at the main menu level that starts at the main display's top left corner and spans its width. On macOS 26 alone (`MenuBarWindows(osMajorVersion:)`, from the running system's version in the composition root), a window at that level of a process whose bundle ID is `com.apple.controlcenter` or `com.apple.systemuiserver`, spanning the top and at most 50 pt high, counts too; and while the main display keeps room for its bar (`StyleGeometry.paints(on:)`, so not with a bar that hides itself), so does such a process's window one level up in the top strip, 4 pt from the top at most. The process's bundle ID comes from its process ID through `NSRunningApplication`, read once per process per check, as `DragGuard` reads the window list's owners; a process named "Control Center" in another language, or another app that takes that name, is told by its bundle ID alone. The displays are read only when the macOS 26 fallback is asked.
- **The windows at the menu level for the style's overlays (`MenuBarWindows.menuLevelWindows`).** On macOS 26 alone, such a process's window at the menu level, at least 600 pt wide and at most 50 pt high, counts as the Window Server's bar, and its windows one level up, at most 50 pt high, are listed as status items (`MenuLevelWindow.Owner.statusBarItem`), which an overlay must sit behind. On macOS 27 and later the list is the one ADR-FURL-2026-11-10-001 used.
- **The press shields' level (`PressShield.windowLevel(menuLevel:statusLevel:osMajorVersion:)`).** One level above the main menu (25) on macOS 27 and later, as ADR-FURL-2026-11-24-003 measured; on macOS 26, one level above the higher of the main menu and status window levels (26), so a shield sits above the status windows assumed there. Everything else about the shields stays as carried below.

### Carried from ADR-FURL-2026-11-24-003

`PressShield.rects` (NookBarCore) gives one shield per divider or extension that is longer than a shown zone makes it (9 pt), on, drawn, placed and not set aside by the last check, while NookBar's items are placed and no change of the zones is under way. The Hidden zone's filler gets a shield of its own, whatever its length, 0 pt included, while it is on, drawn, placed, not set aside, and its window ends within 2 pt of the left edge of an extension that has a shield: from the filler's left edge to where the extension's shield begins, on that extension's bar. A shield covers the item's window across the menu bar's height on the display whose bar holds the window's right end, and ends at the left edge of NookBar's icon when the icon is drawn on that bar; while the icon is drawn, an item on another bar than the icon's, or one the icon is not right of, gets none, since macOS moves NookBar's windows between bars one after another. On the bar of a display narrower than the widest, the longer item of an uneven pair gets none, set aside yet or not: that bar keeps it at an old place and never lays it out. While one divider or extension is drawn long on a bar, the leftmost shield there, the filler's when it has one, reaches 4 pt further left (`PressShield.reach`), which covers the 3.5 pt macOS takes as the item's and stops 3 pt short of the «; a filler never counts as another long item. With a second long divider or extension drawn there, each shield keeps to its own window, since something may then be in view on its left.

`PressShieldController` (NookBarUI) lays each shield in a `PressShieldPanel`: borderless, non-activating, fully transparent, never key or main, in every Space, with no full-screen role, at the main menu level plus one, with `ignoresMouseEvents` set to false on purpose. Its view takes every mouse button and does nothing; NookBar's pointer gestures still see the events through `PointerRevealController`'s monitors. `ZonesController` tells the controller whenever its items are placed, a change begins or ends, or an item's window moves or is covered, also under a held mouse button, and gives it the set-aside items from the check's pure rule on the frames as they are; NookBar closes the shields before it removes its items.

## Rejected alternatives

- These branches on every macOS (agy's first version): on macOS 27 a full-screen app's Space hides the Window Server's bar, yet a status window there would still have counted as the bar on screen.
- Telling Control Center and SystemUIServer by their window owner's name: macOS localizes it, and any app may take the name.
- Status windows as the bar whatever `paints(on:)` says: a bar that hides itself or a full-screen app would still read as shown.
- Lowering the deployment target to macOS 15: breaks ADR-FURL-2026-11-30-001.

### Carried from ADR-FURL-2026-11-24-003

- One shield over the filler and the extension together: each shield follows one item's window, so a filler that leaves its place, or a check that sets an item aside, takes only its own shield down.
- No shield over a filler at 0 pt: its 16 pt window still takes a press as a status item's.
- Disable the long item's button, make its window ignore the mouse, or swallow the press in a subview: measured, the capsule still draws.
- A shield at the main menu level, as the style overlays are (ADR-FURL-2026-11-10-001): the Window Server's Menubar window is in front of it, so it never gets the press.
- Leave `ignoresMouseEvents` untouched on a transparent panel: presses fall through its transparent pixels.
- Paint over the capsule: a paint in front of the bar hides what the bar draws, and the capsule is drawn by macOS.
- An event tap that drops presses over the stretch: it sits in every app's input path, and macOS disables a tap that answers late.
- Shield the stretch on the bar of a display NookBar's windows are not on: NookBar has no frame for its items there, and a shield laid by estimate could take presses meant for another app's item.

## Consequences

- On macOS 27 and later, presence, the overlays' order and the shields are as before (R3 of SPEC-FURL-2026-11-28-001).
- On macOS 26, if the assumptions hold, styles, drags and saving go on with a transparent bar, and the shields sit above its status windows; if they do not, NookBar reads the bar as hidden there and holds its drags and saves, which is safe but does nothing. With a bar that hides itself on macOS 26, arranging waits even while the bar is revealed.
- A macOS 26 Mac's window list must be read before these branches can be called supported; the CHANGELOG says so.

### Carried from ADR-FURL-2026-11-24-003

- A press on the stretch never greys it on the display in use. On another display's bar, in a full-screen Space, with a menu bar that hides itself, and for a long item set aside on a narrower bar, the capsule may still draw.
- A ⌘-drag that starts on the stretch no longer moves NookBar's long item. NookBar's own drags, and the tip to ⌘-drag its items back, apply while every zone shows, when no shield is up.
- NookBar owns one more kind of window near the menu bar. It is not at the main menu level, so the style's count of NookBar's windows there and smoke's check after `kill -9` do not see it, and menu detection leaves out NookBar's own windows.
- macOS's « is left of the stretch and is not covered: the shield's reach ends 3 pt short of it.
- With the filler in place the stretch has two shields, logged as "Press shield: on over hidden-filler at x …; hidden-extension at x …". A press on the filler's window was not measured apart from the extension's before the owner's check of SPEC-FURL-2026-11-24-004.
- ADR-FURL-2026-11-24-001 becomes `superseded`, and every citation of it moves here.
- While macOS has dropped a pair's left item and NookBar has not yet lowered its length, another app's item may sit against the lone long item, and the reach then takes the 4 pt at that item's right edge until the next change.

## Confirmation

`MenuBarWindowsTests` (macOS 27 answers as develop@dff7fec, macOS 26 windows known by bundle ID, a process named "Control Center" in another app refused), `MenuBarPresenceTests`, `PressShieldTests` (`windowLevel` per OS), `PressShieldControllerTests` and `UIBoundaryTests`. Pending: a capture of a macOS 26 Mac's window list (owners, bundle IDs, levels and bounds) with the bar shown, hidden by itself and under a full-screen app, and `make smoke` there.

Carried from ADR-FURL-2026-11-24-003: `PressShieldTests` pin the rule on frames as AppKit reported them, with a negative test per guard, and `HiddenFillerTests` the filler's shield and where the reach goes (R7 of SPEC-FURL-2026-11-24-004). `PressShieldControllerTests` pin the panel's kind and that the shields follow the facts. On the real menu bar, the owner's checks of 2026-11-24 asked the window server which window a press would hit, held the mouse at chosen points with the bar recorded, and read NookBar's `Press shield:` log lines; the owner's check T9 of SPEC-FURL-2026-11-24-004 presses on the filler's part of the stretch.

## Revisit when

A capture of a macOS 26 Mac's window list contradicts the assumptions above, or Apple changes who owns the status windows or their levels. Carried from ADR-FURL-2026-11-24-003: macOS stops drawing the capsule for a press on a status item, or gives an item a way to opt out; NookBar no longer collapses with a long drawn item; the shield must also cover a bar NookBar's windows are not on; or a macOS release puts the Menubar window above the main menu level plus one.
