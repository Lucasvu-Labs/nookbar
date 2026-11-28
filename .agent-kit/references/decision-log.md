# NookBar: decision-log

- One repository, code `FURL`, NookBar's name before 2026-11-03: IDs never change, so new records keep it (the decision-log rejects a record whose code differs from `rootCode`). Records are `decisions/ADR-FURL-YYYY-MM-DD-NNN-<slug>.md`, with the generated `DECISIONS.md` and `CHANGELOG.md` (Keep a Changelog 1.1.0) at the root. `[Unreleased]` stays first; release headings match the `vX.Y.Z` tags.
- CHANGELOG entries cite the records they follow, adding ", proposed" while a cited record is still proposed.
- `ADR-WS-*` IDs are lucasvu-labs workspace rules in `../../lucasvu-labs/decisions/`; they bind NookBar only as `AGENTS.md` "Workspace rules" restates them. Never copy them into `decisions/`.
- `docs/reference/` is frozen and marked binary in `.gitattributes`, so the reference check skips the old draft's breadcrumbs; never update them.
- Check and regenerate: `agk run decision-log check --strict` (`--update` rewrites `DECISIONS.md`); `make ai-config-check` runs the check where the kit is installed, through `scripts/check_decisions.py`: it fails as `--strict` does, except on `REFERENCE_EXTERNAL_UNREADABLE`, which a clone or worktree without `lucasvu-labs` and `agent-kit` next to the workspace (`../../` from the repository) always reports; it lists those references as not checked.
