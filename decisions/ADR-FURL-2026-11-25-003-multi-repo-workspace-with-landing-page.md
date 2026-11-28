---
id: ADR-FURL-2026-11-25-003
status: accepted
date: 2026-11-25
decision-makers: [owner]
scope: ["AGENTS.md", "DECISIONS.md", ".agent-kit/project.json", ".agent-kit/references/decision-log.md", ".agents/mcp_config.json"]
supersedes: []
superseded-by:
refs: ["owner option cards 2026-11-25: multi-repo workspace layout like Clarify + Astro 7.4 & Remotion landing page", SPEC-FURL-2026-11-25-002, ADR-FURL-2026-10-21-002, ADR-FURL-2026-11-03-002, ADR-FURL-2026-11-03-004, ADR-FURL-2026-11-13-002]
---

# NookBar lives in a multi-repo workspace alongside an independent web landing page repository

## Rule

Keep NookBar's Swift repository in `app/` and its Astro + Remotion landing page in an independent Git repository `web/` under the `nookbar` multi-repo workspace root. Zero third-party Swift dependencies and all safety rules in `ADR-FURL-2026-10-21-002` and `ADR-FURL-2026-11-13-002` hold in `app/`.

## Context

On 2026-11-25 the owner asked to add an SEO-first Remotion landing page inspired by `tryonenotch.com/vi/features` using the exact multi-repo workspace layout and tech stack established in `clarify` and `switchboard`: one non-Git workspace directory (`~/WorkSpace/Personal/nookbar`) holding `app/` (the existing native macOS Swift 6.2 repository) and `web/` (an independent Git repository for the marketing site). Keeping two separate Git repositories isolates macOS app release tags, Xcode signing, and Swift zero-dependency rules from frontend npm lockfiles and GHCR Docker releases.

## Decision

- `~/WorkSpace/Personal/nookbar` is a multi-repo workspace (`layout: "multi"` in the root `.agent-kit/project.json`) with no `.git` at the workspace root.
- `app/` holds the existing NookBar macOS repository (`Lucasvu-Labs/nookbar` on `develop`), keeping its own `.git`, `NookBar.xcodeproj`, `NookBarKit/`, `NookBarScanner/`, `Config/Local.xcconfig`, `Makefile`, `AGENTS.md`, `CLAUDE.md`, `.agent-kit/` and `decisions/` intact (`ownsInstructions: true`). External decision directories in `app/.agent-kit/project.json` resolve two levels up (`../../lucasvu-labs/decisions` and `../../agent-kit/decisions`).
- `web/` is an independent Git repository on `develop` built with Astro 7.4 static output, React 19.3 Islands, Tailwind CSS 4.3, pinned Remotion `4.0.547`, Vitest, and an unprivileged `nginx:1.27-alpine-slim` container for GHCR. Third-party npm packages live strictly inside `web/`.
- Automated data validation in `web/` enforces truthful product boundaries matching `app/`: macOS 26+, Developer ID distribution outside the Mac App Store, isolated `NookBarScanner` Accessibility reads, Carbon hotkeys without `Input Monitoring`, zero network connections in the app, crash-safe AppKit divider pairs (no private `MenuBarClientCore`), and 48 pt notch clearance.

## Rejected alternatives

- Putting `web/` inside the Swift Git repository: mixes Node/pnpm lockfiles and container CI into the native macOS commit history and complicates `ADR-FURL-2026-11-13-002`'s zero-dependency repository boundary.
- Running a persistent Node.js SSR server for `web/`: rejected by the owner in favor of Clarify's Astro 7.4 static HTML + React Islands stack (`0 KB` default JS on static content, ~15 MB RAM Nginx container).

## Consequences

- `app/` preserves its full Git history, local signing identity (`Config/Local.xcconfig`) and Swift verification gates (`make -C app check`).
- `web/` develops, tests, and packages container images independently without touching `app/`.

## Confirmation

`agk check .` at the workspace root, `make -C app ai-config-check` and `make -C app check` inside `app/`, and `make -C web check` inside `web/`.

## Revisit when

The owner consolidates all LucasVu Labs product marketing pages into one shared web repository, or retires the standalone NookBar landing page.
