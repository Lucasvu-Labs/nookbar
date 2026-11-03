# NookBar: planning-workflow

- Evidence names the owning module and port (`docs/architecture.md`), the records in `DECISIONS.md` and the workspace rules `AGENTS.md` restates that apply, and the signal that shows the change works. The product spec is being rewritten in `docs/specs/`; until it lands, the old idea spec in `docs/reference/draft-2026-11/docs/specs/` explains intent only.
- Safety check before the plan: does the change hide or move other apps' items, post events, call a private macOS API, run a shell command, ask for a permission, or touch the owner's defaults, data or another app? Is it a V3 area (`AGENTS.md` "Verification")? The plan names each one, and the owner decides it.
- Reuse decision: the closest existing port, adapter, model or view with its path. New system access names its port in `NookBarCore`, its adapter in `NookBarPlatform`, its wiring in `NookBarRuntime` and its fake in the tests. A private API names its public fallback. `docs/reference/` is never a source to copy.
- macOS 26 and 27 differ in how the menu bar hosts status items: a plan for item handling says how each version is covered and checked.
- Deliverable checks: `make test-one FILTER=<Suite>`, `make check`, `make build`, `make smoke` when the app's behavior changed, `make snapshots` when a window, pane or menu changed (read the PNGs and their `.txt`), `make release` and `make sign-check CONFIG=Release` for V3.
- Each plan lists the updates to `README.md`, `docs/architecture.md`, `CHANGELOG.md` and new records in `decisions/`.
- Approval covers the plan's scope only: never a dependency, replaced type, commit beyond the plan, push, tag, release, permission reset or change to another app.
