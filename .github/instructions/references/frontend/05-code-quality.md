# Code Quality: Lint, Format, Types

## Tooling

- **Prettier** (`.prettierrc.json`) formats everything — tabs, single quotes, no trailing commas,
  100-column print width, `prettier-plugin-svelte` for `.svelte` files. Run `npm run format` to
  fix, `npm run format:check` to verify (CI runs the latter).
- **ESLint** (flat config, `eslint.config.js`) — `typescript-eslint` recommended rules +
  `eslint-plugin-svelte` recommended rules (includes Svelte 5 runes awareness and the
  `svelte/no-navigation-without-resolve` rule, see 01) + `eslint-config-prettier` to avoid rule
  conflicts with Prettier. Run `npm run lint`.
- **svelte-check** (`npm run check`) type-checks `.svelte` files against `tsconfig.json`, which
  extends the SvelteKit-generated config with `strict: true` and `noUncheckedIndexedAccess: true`.

Run all three (`lint`, `format:check`, `check`) before considering frontend work done — CI runs
all of them plus `build` on every PR.

## `noUncheckedIndexedAccess` implications

Array/string indexing (`arr[0]`, `str[i]`) types as `T | undefined`, not `T`. Handle it the same
way the codebase already does elsewhere (`src/lib/components/Avatar` usage:
`baby.name[0]?.toUpperCase() ?? '?'`) — optional-chain the access and provide a fallback, rather
than asserting non-null with `!`.

## Editor config

`.editorconfig` in `frontend/` is scoped separately from `backend/.editorconfig` (a .NET project
with different indent conventions) — `root = true` here means it doesn't inherit from anything
above `frontend/`, and `backend/.editorconfig` doesn't reach into `frontend/` either. Tabs for
code, 2-space for JSON/YAML.

## Naming & imports

- Match the existing file style: tabs, single quotes, `interface Props` for component props,
  `camelCase` functions/variables, `PascalCase` component files.
- `src/lib/index.ts` is the untouched SvelteKit scaffold placeholder, not a barrel file — import
  directly from the specific module (`$lib/auth`, `$lib/format`, `$lib/mock/state.svelte`) rather
  than routing new exports through it.
