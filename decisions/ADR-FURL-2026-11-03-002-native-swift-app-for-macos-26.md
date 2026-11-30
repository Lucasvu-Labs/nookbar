---
id: ADR-FURL-2026-11-03-002
status: superseded
date: 2026-11-03
decision-makers: [owner]
scope: ["*"]
supersedes: [ADR-FURL-2026-10-21-001]
superseded-by: ADR-FURL-2026-11-30-001
refs: ["owner option card 2026-11-03: 'Lên macOS 26'", "owner plan approval 2026-11-03", SPEC-FURL-2026-11-03-002, ADR-FURL-2026-10-21-001]
---

# NookBar is a native Swift app for macOS 26 and later, shipped outside the Mac App Store

## Rule

Build NookBar in Swift: AppKit for status items, the secondary bar, events and Accessibility; SwiftUI for Settings. Support macOS 26 and later. Sign releases with Developer ID, notarize them, and ship outside the Mac App Store without the App Sandbox.

## Context

ADR-FURL-2026-10-21-001 proposed macOS 14 and later. The menu bar works differently on each recent release: since macOS 26 Control Center owns every status item window, and macOS 27 hosts status items in a shared bar window. Supporting macOS 14 and 15 too would mean a third behavior to build and test, on machines the owner does not use. clarify and switchboard already require macOS 26. On 2026-11-03, re-initialising the project, the owner chose macOS 26 as the minimum.

## Decision

- Swift. AppKit owns `NSStatusItem` work, the secondary bar windows, events and Accessibility code; SwiftUI draws Settings and onboarding.
- Minimum macOS 26.0. Test on macOS 26 and on the current release (macOS 27 on the owner's Mac).
- Releases are signed with Developer ID with the Hardened Runtime and notarized; no App Sandbox. Automatic updates arrive with the release spec; an updater such as Sparkle 2 is a dependency and needs the owner's word then.
- No server, account or telemetry in version 1.

## Rejected alternatives

- macOS 14 and later (ADR-FURL-2026-10-21-001): three menu bar behaviors to support and test instead of two.
- Mac App Store: the sandbox blocks control of other apps' items, and private calls fail review.
- Electron, Tauri or Mac Catalyst: no direct access to status item internals, event taps or window-server data.

## Consequences

- Users on macOS 14 and 15 cannot install NookBar.
- NookBar needs its own update channel and a notarization step in its release flow.
- Users grant Accessibility, and Screen Recording for item pictures, by hand, so onboarding explains both.
- Private calls stay isolated and are rechecked on every macOS beta.

## Confirmation

`make sign-check CONFIG=Release` shows `LSMinimumSystemVersion=26.0` and the Hardened Runtime; review of the Xcode project (App Sandbox off).

## Revisit when

Apple ships a public API for managing other apps' menu bar items, the owner wants older releases back, or a reduced App Store edition.
