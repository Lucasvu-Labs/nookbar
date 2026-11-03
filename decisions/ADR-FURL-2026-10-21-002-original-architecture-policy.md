---
id: ADR-FURL-2026-10-21-002
status: accepted
date: 2026-10-21
decision-makers: [owner]
scope: ["*"]
supersedes: []
superseded-by:
refs: ["owner requirements for a new app, written as an independent architecture", docs/specs/nookbar-v1.md]
---

# NookBar is written from its own specification with original architecture policy

## Rule

Write the app exclusively from its own specification (`docs/specs/`) and official Apple documentation. Never copy proprietary third-party code, reference logic, interface strings, artwork or third-party proprietary identifiers, and never copy third-party copyleft code into the repository.

## Context

NookBar is an independent native macOS utility designed to manage the status bar. To ensure complete intellectual property independence and technical integrity, NookBar must be created with strict original architectural principles. All behavior, data models, and platform integrations are independently formulated and implemented using official macOS AppKit, CoreGraphics, ApplicationServices, and ScreenCaptureKit APIs.

## Decision

- `docs/specs/` describes behavior independently in our own words, with clear requirements, acceptance criteria, and standard macOS system mechanisms.
- All source code, tests, and assets are written directly from the NookBar specification and Apple's developer documentation.
- NookBar's identifiers, icons, wording, styling, and layouts are 100% original.
- The codebase maintains zero dependencies on proprietary third-party binaries or copyleft licenses.

## Rejected alternatives

- Copying or adapting unauthorized third-party logic: rejected due to intellectual property risks and license violations.
- Forking existing open-source copyleft projects: rejected to maintain full architectural flexibility and licensing independence.

## Consequences

- All behavior, mathematics, and animations are engineered independently from first principles.
- Code reviews verify all new modules, identifiers, and assets against this original architecture rule.

## Confirmation

Automated and manual code reviews verify zero occurrences of third-party proprietary bundle prefixes or identifiers.

## Revisit when

The owner explicitly directs a change in licensing or architecture strategy.
