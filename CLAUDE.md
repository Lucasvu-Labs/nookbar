@AGENTS.md

# Claude Code in NookBar

The kit's Claude adapter, imported from `~/.claude/CLAUDE.md`, maps the policy onto Claude Code: roles, skills, budgets, plan mode and the kit guard. NookBar adds only this:

- Open Claude Code (the CLI or the desktop app's Code tab) on this folder so `CLAUDE.md`, `.claude/`, `.agent-kit/` and `.mcp.json` load. Never edit `~/.claude` global config for this project.
- `.claude/skills` is a relative symlink to `../.agents/skills`, so there is no copy to sync; `make ai-config-check` fails if that changes.
- `.claude/settings.json` turns commit and PR attribution off, also for sessions without the kit, and denies `tccutil`, `killall`, `pkill`, `make reset-permissions` and `make reset-data`, which are the owner's. NookBar keeps no guard of its own: the kit guard covers credentials, destructive commands and global config (ADR-FURL-2026-11-03-004). Personal overrides go in the untracked `.claude/settings.local.json`.
- MCP: `.mcp.json` connects Xcode's own MCP tools (`xcrun mcpbridge`) for building, running tests and rendering SwiftUI previews, once the owner has Xcode open with external agents allowed. The hooks do not see MCP tools, so `.claude/settings.json` allows the Xcode server and denies by name its tools that write, move or delete files, change the project, its build settings, compiler flags, entitlements, Info.plist or String Catalogs, create projects or targets, synthesize input or run code, as clarify does. `make ai-config-check` fails when a server has no rule, or is allowed whole without denying those tools. The fifteen names are those of Xcode 27.1's bridge, which clarify checked on 2026-10-26; check them again after each Xcode update, since a renamed tool would fall under the allow.
