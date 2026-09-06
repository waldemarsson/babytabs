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
- **Vitest** (`npm run test`) runs both test projects; `npm run test:watch` for local development,
  and `npm run test:unit` / `npm run test:component` to run one project alone. Configured in the
  `test` block of `vite.config.ts` (not a separate config file). See "Tests" below.

Run all four (`lint`, `format:check`, `check`, `test`) before considering frontend work done — CI
runs all of them plus `build` on every PR.

## Tests

Two Vitest projects, split by directory:

| Project | Covers | Environment |
| --- | --- | --- |
| `unit` | framework-free logic in `src/lib/*.ts` | node |
| `component` | components in `src/lib/components/` | real Chromium via Playwright |

There is still **no E2E layer** — a full user flow across routes is verified by hand. Route files
are *usually* not component-tested: a typical `+page.svelte` pulls in `$app/navigation`,
`$app/paths`, `requireOnboardedBaby()` and raw `fetch`, so testing one means building a mock
harness first. The exceptions are routes thin enough not to need that harness —
`routes/login/page.test.ts` and `routes/layout.test.ts` both mock two `$app` modules and nothing
else. If a route needs more than that, cover it by extracting instead, in either direction:

- **Logic → a pure `src/lib/*.ts` module**, tested in `unit`. `today-view-model.ts` and
  `weight-chart.ts` do this; `toTodayScreenLayout()` is the pattern at its smallest, lifting three
  `$derived` booleans out of the Today route purely so their combinations can be asserted.
- **Markup and gestures → a `src/lib/components/*.svelte` component**, tested in `component`.
  `Timeline.svelte` was carved out of the Today route for exactly this: it takes its sections as a
  prop and reports taps and long presses through callbacks, leaving navigation and the delete
  request behind in the route.

Component tests earn their place for what extraction *cannot* reach: pointer gestures, `$effect`
lifecycle and cleanup, `bind:` coercion, focus and scroll.

- **Location & naming** — colocated next to the module: `src/lib/format.ts` →
  `src/lib/format.test.ts`. A `.svelte.ts` rune module keeps its full name:
  `i18n/state.svelte.ts` → `i18n/state.svelte.test.ts`. The `unit` project collects
  `src/**/*.test.ts` **excluding** `src/lib/components/**`; the `component` project takes that
  directory. The split is by directory rather than by a `*.svelte.test.ts` suffix precisely
  because the rune-module convention above already claims that suffix — `state.svelte.test.ts` is
  a node test and must not be dragged into the browser.
- **Component tests use `vitest-browser-svelte`** — `await render(Component, props)` (it returns a
  promise), then query via the returned locators (`getByRole`, `getByLabelText`) and assert with
  `await expect.element(...)`. A required `Snippet` prop is supplied with `createRawSnippet` from
  `svelte` rather than a wrapper `.svelte` fixture. `src/vitest-browser.d.ts` is what makes
  `expect.element` and the jest-dom matchers type-check under `svelte-check`.
- **Browser binary required** — `npx playwright install chromium` once locally (CI does
  `--with-deps`, which also installs the system libraries the browser needs). A sandbox without
  those libraries can run `test:unit` but fails `test:component` at browser launch.
- **No Vitest globals** — import `describe`/`it`/`expect`/`vi` from `vitest` in every file. This
  is why `eslint.config.js` needs no globals block and `tsconfig.json` no `vitest/globals` types.
- **No jsdom anywhere** — the `unit` project runs in node, and nothing in it touches the DOM
  (`i18n/state.svelte.ts` already guards `typeof localStorage`); stub browser APIs with
  `vi.stubGlobal` where a test needs one, rather than pulling in jsdom. The `component` project
  uses a real browser instead of a DOM simulation, because the components worth testing there are
  driven by pointer gestures and real layout (`PullToRefresh` walks scroll containers; the Today
  timeline's long-press has a px move tolerance) — asserting those against jsdom would be testing
  the simulation.
- **The simulated _device_ zone is pinned** — `TEST_DEVICE_ZONE` in `vite.config.ts`, currently
  `Pacific/Auckland`. This is the viewer's phone, **not** the app: the app resolves every calendar
  day and clock time in `Europe/Stockholm` (`#lib/app-timezone.js`) wherever the device happens to be.
  Three things follow, and all three bite:
  - **It is deliberately a zone the app never uses.** While the device was pinned to Stockholm too,
    the timezone assertions were unfalsifiable — code correctly pinning the app zone and code
    wrongly reading the device zone emitted byte-identical strings. Auckland is a different
    calendar *date* from Stockholm for ~10 hours a day and inverts DST phase, so a leak fails as a
    wrong date rather than a plausible wrong hour. Flipping to it turned 13 passing tests red.
  - **Expectations come in two flavours.** Stockholm for anything app-pinned (`formatClockTime`,
    `formatEventTime`, `formatBabyAge`, `appDateString`, `appHour`); Auckland for the three
    intentionally device-local functions (`greeting`, `toDatetimeLocalValue`,
    `fromDatetimeLocalValue`). A date test failing by a day is usually a real bug — work out which
    flavour it is before touching it, and never "fix" it by moving the pin back to Stockholm. That
    only re-hides what it caught.
  - **It is set in two places that are not interchangeable.** `test.env.TZ` for the `unit` project,
    and the Playwright provider's `contextOptions.timezoneId` for `component`. `env.TZ` sets the
    variable on the *Node* process; the browser is a separate process that never reads it, so a
    component asserting a clock time silently runs at UTC unless `timezoneId` is set too. Change
    one, change the other.
- **Reset module-level caches in `beforeEach`** — `auth.ts`, `households.ts`, and `breastfeed.ts`
  hold singletons (`cachedMe`, `cachedHousehold`, `cachedAntiforgeryToken`, `startedSession`)
  that survive between tests in a file. Drain them via the exported invalidators, or the suite
  passes in isolation and fails in sequence. `npx vitest run --sequence.shuffle` catches this.
- **Pin a viewport with `page.viewport()`, never `window.resizeTo()`** — `resizeTo` is a no-op for
  a non-popup window, so a test that calls it and then asserts a layout measurement silently runs
  against whatever the default viewport was and passes for the wrong reason. Use
  `await page.viewport(w, h)` from `@vitest/browser/context`, and assert `window.innerHeight` (or
  `innerWidth`) once before the measurement so the test fails if the pin ever stops working.
- **Measure narrow-viewport layout at 320px, not 360** — a screen's outer element commonly carries
  side padding (e.g. `.today`'s 20px), so 360px (the design's narrowest target phone) never
  actually reaches the content; measuring there flatters every child by the padding and can hide
  real text-clipping bugs (see `TodayStatusPanel.test.ts`'s `document.body.style.width = '320px'`
  case). Compute the content width from the actual containing element's padding, not the phone's
  nominal width.
- **Svelte collapses whitespace between inline tags into stray text nodes** — a source-level line
  break/indent between two tags inside an element that a test matches by exact `textContent` (e.g.
  `TodayStatusPanel.test.ts`'s `tile()`) becomes a leading/trailing space, silently breaking the
  match. Suppress it with `>`-line-continuations on the offending tags (see `StatusTile.svelte`'s
  `labelRow` snippet) rather than reformatting the exact-text assertion.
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
  directly from the specific module (`#lib/auth.js`, `#lib/format.js`, `#lib/guard.js`) rather than routing
  new exports through it.
