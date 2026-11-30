---
id: ADR-FURL-2026-11-03-001
status: superseded
date: 2026-11-03
decision-makers: [owner]
scope: ["*"]
supersedes: []
superseded-by: ADR-FURL-2026-12-01-001
refs: ["owner option card 2026-11-03: 'Init mới, code cũ để tham khảo'", "owner answer 2026-11-03: 'chuyển hết vào doc reference, mình sẽ viết lại bản chuẩn chỉnh'", "owner option card 2026-11-03: 'Commit trên nhánh mới'", "owner plan approval 2026-11-03", SPEC-FURL-2026-11-03-002]
---

# NookBar restarts from a fresh skeleton; the Xcode draft is frozen reading material

## Rule

Write NookBar's code fresh in NookBar.xcodeproj and NookBarKit from its own spec and Apple's documentation. docs/reference holds the first prototype and the 2026-11 Xcode draft as frozen reading material: never build, import, copy or edit them.

## Context

From 2026-10-22 to 2026-11-03 another agent wrote a whole draft of the app on the layout of ADR-WS-2026-10-22-001: about 12,000 lines of Swift, an Xcode project, a Makefile, CI and a product spec, none of it committed. The draft was renamed to NookBar only in part (about 700 leftover names), its tracking table claimed every module worked and linked to a folder that no longer exists, and the repository lacked what the owner's other apps (clarify, switchboard) had by then: stable local signing, agent config checks, kit references and project skills. On 2026-11-03 the owner chose to start the project again rather than refactor the draft, keep the draft for reading, and rewrite the product spec.

## Decision

- The draft keeps the paths it had at the repository root under `docs/reference/draft-2026-11/`: `NookBar.xcodeproj`, `NookBar/`, `NookBarScanner/`, `NookBarKit/` (without its build output), `Makefile`, `.github/workflows/ci.yml`, `.swift-format` and `docs/specs/` (the idea spec and the feature tracking table). Its `AGENTS.md`, `README.md` and `CHANGELOG.md` are kept as `*.draft.md`, so no agent runtime loads them; its kit manifest is not copied, since a nested manifest would be taken for another project. Checksums taken before the move matched after it.
- The first prototype (`prototype/`, `resources/`, `tests/`, `Makefile`) stays where it was; `docs/reference/README.md` indexes both.
- `.gitattributes` marks `docs/reference/**` binary: it is never diffed, merged or normalized, and `git grep -I`, which the kit's decision-log uses to find breadcrumbs, skips the frozen copies.
- The owner's artwork moves into the new app: the app icon, the template menu bar icon and the accent colour. Code, strings and project settings are written new.
- SPEC-FURL-2026-11-03-002, in the kit's state, is the skeleton's specification until the rewritten product spec lands in `docs/specs/`; ADR-FURL-2026-10-21-002 still names `docs/specs/` as the app's source.
- The product decisions ADR-FURL-2026-10-22-003 (proposed), -004, -005 and -006 keep binding the rewrite. Their scopes name the draft's files; each feature that returns re-points them with a superseding record.
- Outside `docs/reference/`, `decisions/`, `DECISIONS.md` and `CHANGELOG.md`, nothing carries the earlier codename except the record code `FURL`.

## Rejected alternatives

- Keep the draft and refactor it into the standard layout: the owner did not trust its quality and wants each feature rebuilt from a spec.
- A fresh skeleton, then moving the draft's modules in one by one: the owner chose a clean start.
- Leaving the draft untracked or out of the repository: the owner wants the history to keep it.

## Consequences

- The skeleton runs but has no menu bar management yet; each feature comes back through its own spec, with tests written first.
- Reading the draft stays useful for intent, formulas and edge cases, and for what went wrong; copying from it is a review finding.

## Confirmation

`make check` (lint and search cover only the new sources; `docs/reference` is outside every target), the checksum comparison recorded in SPEC-FURL-2026-11-03-002, and review.

## Revisit when

The rewritten features cover the draft and the owner wants the reference folder removed.
