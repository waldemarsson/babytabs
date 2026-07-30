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
- **Vitest** (`npm run test`) runs the unit suite; `npm run test:watch` for local development.
  Configured in the `test` block of `vite.config.ts` (not a separate config file). See "Tests"
  below.

Run all four (`lint`, `format:check`, `check`, `test`) before considering frontend work done — CI
runs all of them plus `build` on every PR.

## Tests

Unit tests only, over the framework-free logic in `src/lib/*.ts`. There is no component-test or
E2E layer — a change to `.svelte` markup or a user flow is still verified by hand.

- **Location & naming** — colocated next to the module: `src/lib/format.ts` →
  `src/lib/format.test.ts`. A `.svelte.ts` rune module keeps its full name:
  `i18n/state.svelte.ts` → `i18n/state.svelte.test.ts`. The runner collects `src/**/*.test.ts`.
- **No Vitest globals** — import `describe`/`it`/`expect`/`vi` from `vitest` in every file. This
  is why `eslint.config.js` needs no globals block and `tsconfig.json` no `vitest/globals` types.
- **Node environment, no jsdom** — nothing under test touches the DOM (`i18n/state.svelte.ts`
  already guards `typeof localStorage`). Stub browser APIs with `vi.stubGlobal` where a test
  needs one; don't add jsdom to pull a module into scope.
- **Time zone is pinned** to `Europe/Stockholm` via `test.env.TZ`. Deliberately not UTC:
  `formatBabyAge` reconciles a UTC calendar birth date against a local-time `now`, and that
  reconciliation is a no-op at UTC. Don't "fix" a date test by changing the pin.
- **Reset module-level caches in `beforeEach`** — `auth.ts`, `households.ts`, and `breastfeed.ts`
  hold singletons (`cachedMe`, `cachedHousehold`, `cachedAntiforgeryToken`, `startedSession`)
  that survive between tests in a file. Drain them via the exported invalidators, or the suite
  passes in isolation and fails in sequence. `npx vitest run --sequence.shuffle` catches this.
- **Thin `fetch` wrappers are deliberately untested** — `bottles.ts`, `sleep.ts`, `weights.ts`,
  `babies.ts`, `events.ts` and the HTTP halves of `auth.ts`/`breastfeed.ts` are all "build URL,
  send JSON, throw `parseErrorMessage` on `!res.ok`, return `res.json()`". A test there asserts
  the stub returned what the stub was told to return. Test the logic they wrap instead.
- **Coverage** — `npm run test:coverage`, scoped to `src/lib/**`. No threshold is enforced and it
  does not run in CI; it's a local tool for finding gaps. Gotcha: the text table **omits
  fully-covered files**, so a module missing from the report is at 100%, not uncovered — check
  `coverage/coverage-final.json` before concluding anything is unmeasured.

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
  directly from the specific module (`$lib/auth`, `$lib/format`, `$lib/guard`) rather than routing
  new exports through it.
