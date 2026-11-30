---
id: ADR-FURL-2026-12-01-001
status: accepted
date: 2026-12-01
decision-makers: [owner]
scope: ["*"]
supersedes: [ADR-FURL-2026-11-03-001]
superseded-by:
refs: ["owner option card 2026-12-01: remove app/docs/reference for open-source release", ADR-FURL-2026-10-21-002, ADR-FURL-2026-11-03-001]
---

# Remove the retired prototype and 2026-11 Xcode draft from the repository

## Rule

Write NookBar's code in NookBar.xcodeproj and NookBarKit exclusively from docs/specs/nookbar-v1.md and official Apple documentation. Keep the retired prototype and 2026-11 Xcode draft out of the repository.

## Context

`ADR-FURL-2026-11-03-001` froze the first prototype and the 2026-11 Xcode draft under `docs/reference/` as non-buildable reading material until the clean-room rewrite covered every slice. Slices 1–14 are now complete and verified (`v0.3.0`), and the repository is being prepared for public open-source release under the MIT License (`ADR-FURL-2026-11-30-002`). On 2026-12-01, the owner chose to delete `docs/reference/` from the repository and rewrite history to omit the legacy prototype and draft.

## Decision

- Delete `docs/reference/` (all prototype and 2026-11 draft files) and `.gitattributes` from `app/` and exclude them from the rewritten repository history.
- Keep `NookBar.xcodeproj`, `NookBar/`, `NookBarScanner/`, and `NookBarKit/` as the sole source of truth, written strictly from `docs/specs/nookbar-v1.md` and Apple's official documentation (`ADR-FURL-2026-10-21-002`).
- Remove `docs/reference/` exclusions and instructions from `AGENTS.md`, `docs/`, `.agent-kit/`, and `.agents/`.

## Rejected alternatives

- Retaining `docs/reference/` in the open-source tree: leaves 143 obsolete, non-compiling prototype files and earlier codenames in the public repository.
- Gitignoring `docs/reference/` locally without removing it from Git history: historical blobs would remain in the public repository.

## Consequences

- Contributors see only the current, verified Swift 6 codebase and active specification.
- `docs/reference/` no longer requires `.gitattributes` binary marking or search exclusions.

## Confirmation

`git ls-files docs/reference` is empty, `agk run decision-log check` passes, and `make check`, `make build`, and `make release` succeed.

## Revisit when

Never; the rewrite superseded the prototype and draft permanently.
