---
id: ADR-FURL-2026-11-08-001
status: superseded
date: 2026-11-08
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarScanning/**", "NookBarScanner/**", "NookBarKit/Sources/NookBarScannerInterface/**", "NookBarKit/Sources/NookBarPlatform/**", "NookBarKit/Package.swift", "NookBar.xcodeproj/**", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by: ADR-FURL-2026-11-10-003
refs: ["owner option card 2026-11-08: 'Duyệt, bắt đầu' (SPEC-FURL-2026-11-08-001)", SPEC-FURL-2026-11-08-001, SCAN-01, SCAN-02, SCAN-04, SCAN-06, SCAN-07, HIDE-33]
---

# Other apps' Accessibility is read only in NookBarScanner

## Rule

Make every Accessibility call into another app in NookBarScanner, through NookBarScanning, which no other target links. The app asks over XPC and waits at most 1 s. The scanner checks its own trust before reading, never prompts, and only reads. One grant to NookBar.app covers it.

## Context

An app that hangs can block an Accessibility call for its whole messaging timeout, and NookBar reads the extras menu bar of every running app, so the reads must not run in the app's process (SCAN-01). NookBarScanner, an XPC service in `Contents/XPCServices`, has existed since the skeleton but answered only a version handshake. Slice 3 (SPEC-FURL-2026-11-08-001) makes the first reads. On 2026-11-07, a build of the app whose service called `AXIsProcessTrusted` showed tccd attributing the service's check to NookBar.app (`AUTHREQ_SUBJECT: subject=com.lucasvu-labs.nookbar`, `authValue=2`), so the service needs no grant of its own.

## Decision

- The reads live in the package module `NookBarScanning`: `ExtrasBarScan` over the seam `AccessibilityReading`, and `SystemAccessibility`, the only shipped code that calls `AXUIElementCreateApplication`, `AXUIElementCopyAttributeValue`, `AXUIElementCopyMultipleAttributeValues` or `AXUIElementSetMessagingTimeout`. Only the NookBarScanner target links it.
- The XPC contract in `NookBarScannerInterface` carries one request (process IDs) and one reply (trust, each app's outcome, its elements) as NSSecureCoding classes with an allow-list, capped at 512 elements and 256 characters per string, and the app applies the caps again as it decodes.
- The scanner reads its trust first and makes no Accessibility call while it is not trusted; it sets a 100 ms messaging timeout on every element and starts no read after 500 ms. The app waits at most 1 s, opens a new connection per call, and requires the service's code-signing identifier.
- The scanner only reads: no action, no attribute change, no event.

## Rejected alternatives

- The reads in the NookBarScanner target: SwiftPM could not test them with fakes.
- The reads in NookBarPlatform: the app would link the Accessibility calls into other apps that SCAN-01 keeps out of its process.
- A grant of its own for the service: tccd attributes the service's calls to NookBar.app, so a second grant would only confuse the user.

## Consequences

- A later feature that presses or reads another app's item through Accessibility, such as click delegation, goes through NookBarScanner too, or changes this record.
- The Permissions pane shows Accessibility from NookBar's own check and the scanner's last answer: a scanner that says it is not trusted makes it not allowed (SCAN-06, PERM-03).
- `make sign-check CONFIG=Release` fails when a Mach-O file outside NookBarScanner imports an `AXUIElement` or `AXObserver` call.

## Confirmation

`ScanBoundaryTests` fails when a shipped file outside `NookBarScanning` names an Accessibility read, or any shipped file presses, changes or posts events; `ExtrasBarScanTests` checks trust, timeouts, the deadline and the caps with fakes; `ScanContractTests` checks the secure coding and the caps on decode; `make smoke` reads the menu bar through the real service; `scripts/check-release-bundle.sh` checks the Release bundle's imports.

## Revisit when

macOS attributes an XPC service's Accessibility calls to the service rather than to its app, or NookBar needs Accessibility calls into other apps that cannot wait for an XPC round trip.
