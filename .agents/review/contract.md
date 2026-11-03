# Review contract: NookBar's additions

The kit's review contract owns the procedure (the Review Packet, the lookups, the gate, the delta rounds and the coverage ledger). This file adds what a NookBar review checks; `AGENTS.md` decides when the independent review runs and keeps its delta rounds at two.

## What to review against
- The request and, for planned work, the approved spec with one row per deliverable.
- `AGENTS.md`: scope, the workspace rules it restates, the layers, safety, the toolchain, the coding rules and the verification tiers.
- `DECISIONS.md` and the records in `decisions/`: every decision in scope. A change that contradicts one without the owner's word is a finding.
- `docs/architecture.md`: modules and the dependency rule, the composition root, the ports, the processes.
- `.agents/review/security.md` when the change touches what it lists.
- `CHANGELOG.md`: a change a user can see has its line under `[Unreleased]`, worded for users.
- The String Catalogs: new interface text has its reviewed Vietnamese translation in the same change, looked up with `bundle: .module` in `NookBarUI`.

## Two passes
1. **Fit.** Mark each deliverable `DONE`, `CHANGED` (a deviation the owner approved), `MISSING` or `UNVERIFIED`. Then check scope (nothing unasked, nothing dropped), reuse (no new dependency, replaced type or parallel abstraction without the owner's word; nothing copied from `docs/reference/`), placement (values and ports in Core; system access in a Platform adapter; UI on Core only; wiring only in `NookBarRuntime`) and the docs.
2. **Behavior.** Trace each changed path from its input to its effect, then the ways it goes wrong:
   - a permission not granted, or lost after an ad hoc rebuild;
   - another copy of NookBar running, or starting at the same moment;
   - another menu bar manager running; a display added, removed or changed; macOS 26 and 27 differences;
   - NookBarScanner hanging, crashing or answering late;
   - quitting, SIGTERM or a crash in the middle of a change: no item may stay out of view;
   - Swift 6 concurrency: `Sendable` values, main-actor state, callbacks from AppKit, Dispatch and XPC, `deinit`;
   - a test or `make smoke` that would touch the owner's real defaults, data, permissions or other apps.

For every candidate finding, confirm the condition that reaches it, the code that controls it and the consequence. Group findings that share one root cause, and leave style preferences out.

## Tests as evidence
- Ask whether a test would fail if the change were wrong: the boundary crossed, the single-copy rule flipped, an adapter missing from the wiring, a translation missing. A missing test is a finding when that behavior is in scope.
- The evidence comes from the final state of the code and matches the tier; a required check that did not run is a finding.

## Gate
- `PASS`, `PASS_WITH_NOTES` (non-blocking notes only) or `BLOCK`; at most 12 findings, P0 to P3, each with file and line, evidence, impact and the smallest safe fix.
- `BLOCK` for any safety, security, data-loss, correctness or concurrency issue, unjustified scope, a `MISSING` deliverable, an `UNVERIFIED` one without a recorded outside blocker, or a required check that did not run.
- On `BLOCK`, the main thread fixes the accepted findings, reruns the checks and sends the same reviewer only the delta. After two delta rounds, the owner decides.
