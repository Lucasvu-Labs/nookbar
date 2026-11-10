---
id: ADR-FURL-2026-11-10-001
status: accepted
date: 2026-11-10
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarUI/StyleController.swift", "NookBarKit/Sources/NookBarUI/StyleOverlay.swift", "NookBarKit/Sources/NookBarCore/StyleGeometry.swift", "NookBarKit/Sources/NookBarPlatform/MenuBarWindows.swift", "NookBarKit/Sources/NookBarPlatform/WallpaperSampler.swift", "NookBar/NookBarRuntime.swift", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by:
refs: [SPEC-FURL-2026-11-10-002, STYLE-01, STYLE-07, STYLE-08, STYLE-11, STYLE-12, STYLE-15, "S0 gate G9: a mouse-transparent window at level 24 sits right behind its display's Menubar window", "owner's standing word of 2026-11-08 and 2026-11-10: 'làm hết các slice 1 lần đi em', no option cards (Q1 to Q13 of SPEC-FURL-2026-11-10-002)", "owner option card 2026-11-10: 'Chấp nhận cả ba' for ADR-FURL-2026-11-09-002, ADR-FURL-2026-11-10-001 and ADR-FURL-2026-11-10-002"]
---

# The menu bar's style paints in overlay windows behind the Window Server's menu bar, and hides whenever that is not sure

## Rule

Paint a menu bar style only in NookBar's own overlays at the main menu level: one per styled display, mouse-transparent, never key, no full-screen role. Keep each behind its display's Menubar window, and hide it when not, when that bar is not shown or hides itself, or when the list cannot be read.

## Context

On macOS 27 the Window Server draws each display's menu bar as a "Menubar" window at the main menu level, and no app item has a window of its own (finding 2 of the product spec). S0's gate G9 found that a mouse-transparent window at that level sits right behind its display's Menubar window, and that the bar draws its titles and items over it. The draft painted a window at the same level and never checked where it landed, never hid it under a full-screen app (STYLE-12) and sampled no wallpaper. A paint in front of the bar would hide every menu title and item, and a strip left over an app when the bar slides away would cover the app's content. Apple's own options, Show menu bar background and Reduce Transparency, belong to the user (product rule 6).

## Decision

- One `StyleOverlayPanel` per display whose style paints: borderless, non-activating, `ignoresMouseEvents`, never key or main, in every Space, stationary, `fullScreenNone`, at `CGWindowLevelForKey(.mainMenuWindow)`. Its frame is `MenuBarGeometry`'s bar, down to the bottom of the Window Server's 33 pt bar on a display with a notch, plus a 4 pt shadow, the gap above the secondary bar.
- `StyleController` reads the window list through `MenuLevelWindowReading` (owners, numbers and bounds, no names, no permission). An overlay is ordered in transparent and paints only once the list shows it behind its display's Menubar window; the Window Server lists a new window some 50 ms after the order (measured on 2026-11-10), so the list is read 50 ms later and every 50 ms after, at most ten times, and an overlay still unlisted is hidden. One listed in front of its Menubar window is hidden and logged once a session; a display whose Menubar window is not listed, or whose visible frame leaves the bar under 24 pt (a bar that hides itself), has its overlay hidden or gets none; an unreadable list hides them all. It rebuilds on a display change, a wake, a change of Space (and again 1 s later), and another app coming forward, and changes a window only when its frame or look changed.
- The overlays draw with Core Animation's layers and AppKit's effect and glass views, so nothing draws while the look stays; a change fades over 0.25 s on the display's display link, asked for the display's full rate, with nothing at all under Reduce Motion.
- The contrast warning estimates the wallpaper behind the bar from the desktop picture's file (`WallpaperSampler`, ImageIO), never from the screen, and never opens a file in a folder macOS guards with a prompt.
- The style lives in `settings.json` (`appearance`); NookBar writes no defaults key for it.

## Rejected alternatives

- Trust G9 and never check the order: a later macOS or a Space change could put the paint in front of the bar.
- Follow a bar that hides itself by polling the window list: wakeups at idle (PERF-02) for a strip that could still lag the bar; NookBar paints nothing there instead (Q2 of the slice spec).
- Turn on Show menu bar background or write another app's setting: product rule 6.
- Sample the screen with ScreenCaptureKit for the contrast: it needs Screen Recording; that is STYLE-16, slice 14.

## Consequences

- With the menu bar set to hide itself, the style does not show on that display.
- An overlay that macOS puts in front of the bar is hidden until the next rebuild, and Settings says so.
- The style costs nothing at idle once drawn; `make measure` checks it with the style on.

## Confirmation

`StyleControllerTests`, `StyleOverlayTests`, `StyleTransitionTests`, `MenuBarPresenceTests`, `StyleGeometryTests`, `WallpaperSamplerTests` and `StyleBoundaryTests`; smoke step 20 (the overlays behind each menu bar, closed on SIGTERM, none left after `kill -9`); `make measure`'s styled idle run and its fade on each display.

## Revisit when

macOS stops drawing the menu bar in the Window Server, the order check finds the overlay in front of the bar on this Mac, or the owner wants the style on a bar that hides itself.
