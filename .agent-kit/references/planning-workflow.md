# NookBar: planning-workflow

- Evidence names the owning module and port (`docs/architecture.md`), the records in `DECISIONS.md` and the workspace rules `AGENTS.md` restates that apply, and the signal that shows the change works. The product spec is `docs/specs/nookbar-v1.md`: a slice spec cites the requirement IDs it builds, waits for the S0 gates they carry, and updates the product spec in the same change when it splits a requirement or fixes a value.
- Safety check before the plan: does the change hide or move other apps' items, post events, call a private macOS API, run a shell command, ask for a permission, or touch the owner's defaults, data or another app? Is it a V3 area (`AGENTS.md` "Verification")? The plan names each one, and the owner decides it.
- Reuse decision: the closest existing port, adapter, model or view with its path. New system access names its port in `NookBarCore`, its adapter in `NookBarPlatform`, its wiring in `NookBarRuntime` and its fake in the tests. A private API names its public fallback.
- macOS 26 and 27 differ in how the menu bar hosts status items: a plan for item handling says how each version is covered and checked.
- Deliverable checks: `make test-one FILTER=<Suite>`, `make check`, `make build`, `make smoke` when the app's behavior changed, `make snapshots` when a window, pane or menu changed (read the PNGs and their `.txt`), `make release` and `make sign-check CONFIG=Release` for V3.
- Each plan lists the updates to `README.md`, `docs/*.md`, `CHANGELOG.md` and new records in `decisions/`.
- Approval covers the plan's scope only: never a dependency, replaced type, commit beyond the plan, push, tag, release, permission reset or change to another app.
