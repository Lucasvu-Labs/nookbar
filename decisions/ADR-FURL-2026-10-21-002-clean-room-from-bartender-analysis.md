---
id: ADR-FURL-2026-10-21-002
status: proposed
date: 2026-10-21
decision-makers: [owner]
scope: ["*"]
supersedes: []
superseded-by:
refs: ["owner option-card answers 2026-10-21: requirements for a new app, written clean-room", docs/specs/furl-v1.md]
---

# Furl is written from its own spec, clean-room from the Bartender analysis

## Rule

Write Furl only from docs/specs and Apple's documentation. Never copy Bartender code, decompiled pseudocode, interface text, images or names. Never copy Ice source (GPL-3.0) unless the owner first chooses GPL-3.0 for Furl.

## Context

The spec comes from static analysis and a live run of Bartender 7.1.0 (build 700013, Developer ID team 24J875RH8J) with REA and Hopper on 2026-10-21. Behaviour and platform facts, such as which macOS calls exist, can be described freely; Bartender's code, text and artwork are its owner's, and its licence may forbid reverse engineering. Ice (jordanbaird/Ice) is open source under GPL-3.0: reading it is fine, copying it makes Furl a derivative work under that licence.

## Decision

- `docs/specs/` describes behaviour in our own words, with acceptance criteria and the macOS mechanisms. Its evidence appendix cites Bartender classes and addresses as references only, never code.
- Source, tests and assets are written from the spec and Apple's documentation. Nobody pastes decompiled output or Bartender strings into them.
- Furl's names, icons, wording and layouts are its own.
- Ice may be read to understand platform behaviour; none of its code is copied while Furl is not GPL-3.0.

## Rejected alternatives

- Port decompiled Bartender logic: copyright infringement and a likely licence breach.
- Fork Ice: the fastest start, but it binds Furl to GPL-3.0. The owner can still choose it later.

## Consequences

- Some behaviour has to be rediscovered by experiment instead of copied.
- Reviews check new code, strings and assets against this rule.

## Confirmation

Code review against this rule, including a search of source and resources for Bartender identifiers (its class names and the `surteesstudios` bundle prefix).

## Revisit when

The owner chooses GPL-3.0 for Furl, or obtains a licence from Bartender's owner.
