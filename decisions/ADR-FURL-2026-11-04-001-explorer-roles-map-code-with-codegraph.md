---
id: ADR-FURL-2026-11-04-001
status: accepted
date: 2026-11-04
decision-makers: [owner]
scope: [".agent-kit/project.json", ".claude/agents/**", ".claude/settings.json", ".agents/mcp_config.json", ".gitignore", "CLAUDE.md"]
supersedes: []
superseded-by:
refs: ["owner option card 2026-11-04: CodeGraph for clarify, nookbar and switchboard", "owner option card 2026-11-04: commit on spike/s0", ADR-FURL-2026-11-03-004]
---

# NookBar's explorer roles map code with CodeGraph

## Rule

Set `search.codegraph`; render `explorer` and `explorer-deep` with `agk render-roles`, never by hand; allow only `mcp__codegraph__codegraph_explore`; give Antigravity the server in `.agents/mcp_config.json`; keep the index in the ignored `.codegraph/`.

## Context

On 2026-11-04 the owner turned CodeGraph on for the Swift apps being worked on, NookBar among them, and off for the projects on hold. ADR-FURL-2026-11-03-004 lists where NookBar keeps its agent config and names no project agents and no Antigravity MCP config, so the files that connect CodeGraph get a record of their own. CodeGraph 1.6.2 indexes Swift, follows `.gitignore` and `.git/info/exclude`, and skips git worktrees; a session in a worktree walks up to the main checkout's index.

## Decision

- `.agent-kit/project.json` sets `search.codegraph` to true, so the card says `codegraph yes` on every runtime.
- `explorer` and `explorer-deep` in `.claude/agents/` are rendered by `agk render-roles` with CodeGraph's MCP server (`codegraph serve --mcp --path .`). `agk check .` fails when one is edited by hand and warns when the kit renders it differently; the other roles stay the kit's.
- `.claude/settings.json` allows only `mcp__codegraph__codegraph_explore`, the read-only tool those roles use.
- `.agents/mcp_config.json` gives Antigravity the same server, with absolute paths so it does not depend on the folder or `PATH` Antigravity starts it with. Codex runs `codegraph explore` in the shell.
- The index lives in `.codegraph/` at the root, which `.gitignore` ignores. `codegraph init -y` builds it, CodeGraph's file watcher keeps it fresh, and `codegraph sync` refreshes it by hand.
- This adds to the layout of ADR-FURL-2026-11-03-004, which stands as it is.

## Rejected alternatives

- Hand-written copies of the roles: `agk check .` reports a copied role as a fork, and a copy drifts from the kit.
- A CodeGraph server in `.mcp.json` for the main thread: the kit runs CodeGraph only inside the search role, and `scripts/check_ai_config.py` would need rules for a whole new server.

## Consequences

- Mapping unfamiliar code takes one CodeGraph call instead of many reads.
- The index is local to this Mac; a fresh clone runs `codegraph init -y` once.
- A kit update can leave the rendered roles stale; `agk check .` warns and `agk render-roles` renders them again.

## Confirmation

`make ai-config-check` (`agk check .`, the decision check and `scripts/check_ai_config.py`), `codegraph status`, and review of every change to the paths in scope.

## Revisit when

NookBar goes on hold or is finished (turn CodeGraph off then), CodeGraph changes its MCP tools or index layout, or the kit renders project roles another way.
