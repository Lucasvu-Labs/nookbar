# furl

Furl is a native macOS menu bar manager: it hides, shows and arranges other apps' menu bar icons, keeps the hidden ones in a secondary bar, and adds quick search, hotkeys, rules and menu bar styling. This file is Furl's identity on top of the owner's agent kit (shared policy, skills, roles, guard and tools); where it is stricter, it wins. Runtimes: Claude Code, Antigravity and Codex all load this file, Claude Code through `CLAUDE.md`, which imports it; never add `.codex/`, Copilot, Kiro or Gemini CLI files (ADR-FURL-2026-10-29-001). Cloud and remote sessions have no kit: follow this file alone and say so. Decisions: [DECISIONS.md](DECISIONS.md). Specs go in `docs/specs/` (none yet).

## Stack
- Swift, with AppKit for status items, the secondary bar, event handling and Accessibility, and SwiftUI for settings and onboarding. macOS 14 and later, signed with Developer ID, notarized and shipped outside the Mac App Store without the App Sandbox (ADR-FURL-2026-10-21-001).
- No server, database, sign-in, port or deploy entry.
- Not scaffolded yet: the Xcode project, test targets and CI come with the first implementation plan.

## Rules
- Build from the spec, never from Bartender: no Bartender code, decompiled pseudocode, interface text, images or names in this repo, and no source copied from Ice (GPL-3.0) unless the owner first chooses GPL-3.0 for Furl (ADR-FURL-2026-10-21-002).
- Keep private macOS calls (window-server and private status bar selectors) behind one adapter with a public-API fallback, and list each one in the spec: any macOS release can change them.
