---
applyTo: "frontend/**"
---

# Frontend — Mandatory Best Practices

This repo's canonical frontend conventions live under `.github/instructions/references/frontend/`,
split by topic. These files are updated independently of your training data — treat them as the
source of truth, not your priors. This is the same file both GitHub Copilot (via `applyTo` above)
and Claude Code (via `frontend/CLAUDE.md`, which points back here) are configured to read.

**Before writing, editing, or reviewing any code under `frontend/`, you MUST:**

1. Read the sub-file(s) relevant to your task, using the routing table below. Read directly — no
   need to open the index first.
2. Apply the documented conventions to any code you write or modify.
3. When a change conflicts with a documented practice, follow the documented practice unless the
   user explicitly overrides it — call out the conflict rather than silently deviating.
4. When a reference file is outdated or wrong relative to the actual codebase, flag it to the user
   instead of silently ignoring it.

## Topic routing

Read the file(s) whose topic your change touches. When a change spans several topics, read all
that apply. If you genuinely cannot tell which topic covers your change, read all sub-files rather
than guessing.

| If your change touches… | Read |
| --- | --- |
| Routes, `+page`/`+layout` files, navigation, the static adapter/build output | `references/frontend/01-project-structure.md` |
| Component props, snippets, `#lib/components/*` | `references/frontend/02-components.md` |
| `$state`/`$derived`/`$effect`, shared `.svelte.ts` state modules, data flow | `references/frontend/03-state-and-runes.md` |
| CSS, design tokens, `global.css`, `design_handoff_babytabs/` | `references/frontend/04-styling.md` |
| Lint/format/type-check tooling, unit tests, naming, import order | `references/frontend/05-code-quality.md` |
| Any user-facing string, translation keys, `#lib/i18n/*` | `references/frontend/06-i18n.md` |

This applies to new files, edits to existing files, and code review/feedback on frontend changes.
Treat it as a hard requirement, not a suggestion.

The repository may be public: also follow
[`AGENTS.md` § Public repository hygiene](../../AGENTS.md#public-repository-hygiene) (no secrets,
personal domains or email addresses, real family data or database backups in code, tests or docs).

## Gotchas

- Screenshotting the frontend with stubbed API responses (Playwright `page.route`): create the context with `serviceWorkers: 'block'` — the app registers its service worker in dev too, and its fetches bypass `page.route`, so the stubs never fire and the app redirects to `/login`.
