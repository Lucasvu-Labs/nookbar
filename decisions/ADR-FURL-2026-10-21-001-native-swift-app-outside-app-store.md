---
id: ADR-FURL-2026-10-21-001
status: proposed
date: 2026-10-21
decision-makers: [owner]
scope: ["*"]
supersedes: []
superseded-by:
refs: ["owner request 2026-10-21: create a repo and name the project", "owner option-card answers 2026-10-21: whole-app spec detailed enough to build a new app, with a live observation run", docs/specs/nookbar-v1.md]
---

# NookBar is a native Swift app for macOS 14 and later, shipped outside the Mac App Store

## Rule

Build NookBar in Swift: AppKit for status items, the secondary bar, events and Accessibility; SwiftUI for settings. Support macOS 14 and later. Sign with Developer ID, notarize, and ship outside the Mac App Store without the App Sandbox.

## Context

Managing other apps' menu bar icons needs the Accessibility permission, synthesized mouse events and window-server queries, and the reference app also calls private status bar and window-server functions. The App Sandbox blocks most of this, and App Review rejects private calls. Existing native menu bar managers on macOS 14+ run outside the App Sandbox, require macOS 14, has no App Sandbox entitlement, is notarized with Developer ID and updates itself with Sparkle.

## Decision

- Swift. AppKit owns `NSStatusItem` work, the secondary bar windows, CGEvent and Accessibility code; SwiftUI draws settings and onboarding.
- Minimum macOS 14. Test on the minimum and on the current release (macOS 26 on the owner's Mac).
- Developer ID signing with the hardened runtime and notarization; updates through Sparkle 2 with an EdDSA-signed appcast; no App Sandbox.
- No server, account or telemetry in version 1.

## Rejected alternatives

- Mac App Store: the sandbox blocks control of other apps' items, and private calls fail review.
- Electron or Tauri: no direct access to status item internals, event taps or window-server data without native modules, at many times the size of a native menu bar utility.
- Mac Catalyst: no control over the menu bar's status items.

## Consequences

- NookBar needs its own update channel and a notarization step in its release flow; the workspace's image and deploy tooling does not apply.
- Users grant Accessibility, and Screen Recording for icon images, by hand, so onboarding has to explain both.
- Private calls must be isolated and rechecked on every macOS beta.

## Confirmation

Review of the Xcode project when it is created (deployment target 14.0, hardened runtime on, App Sandbox off), and a release checklist that notarizes every build.

## Revisit when

Apple ships a public API for managing other apps' menu bar items, or the owner wants a reduced App Store edition.
