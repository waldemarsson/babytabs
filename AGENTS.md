# Agent notes

## Public repository hygiene

This repository may be public. Anything committed — code, tests, fixtures, docs, screenshots,
commit metadata, PR titles and bodies — can be read by anyone and stays in git history after it
is deleted. Before every commit and PR, check that none of the following is in it:

- **Secrets:** API keys, tokens, passwords, connection strings, private keys, `.env` files. Read
  them from environment variables or user secrets; a committed template is `.env.example` with
  placeholder values only.
- **Apple signing:** Team IDs (`DEVELOPMENT_TEAM` stays `""` in every Xcode target — set your team
  locally and don't commit it; a `Local.xcconfig` override is gitignored), certificates and keys
  (`*.p12`, `*.p8`, `*.cer`), provisioning profiles (`*.mobileprovision`), CloudKit, App Store
  Connect or TestFlight credentials.
- **Personal domains and home infrastructure:** the owner's domains, NAS/Traefik/Tailscale
  hostnames, IP addresses or network layout. Use `example.com`, `example.test` or
  `example.internal` in code, tests and docs. Don't copy existing occurrences into new files.
- **Email addresses:** no personal or work addresses in code, tests or docs (use
  `@example.com`); commit as your GitHub `noreply` address.
- **Real family data:** no real baby or family names, birthdates or logged events in fixtures,
  seed data or screenshots — make them up.
- **Backups and exports:** no real SQLite databases (`*.db`, `*.sqlite*` and their `-wal`/`-shm`
  sidecars) or migration export dumps (`babytabs-export*.json`); all are gitignored. Name
  synthetic fixtures something else (`sample-backup.json`) so they can be committed.
- **Internal paths and URLs:** no URLs of internal tools (self-hosted trackers, agent sessions,
  the factory machine) and no machine-specific paths (`/Users/<name>/…`); use repo-relative
  paths.

## Gotchas

- Screenshotting the frontend with stubbed API responses (Playwright `page.route`): create the context with `serviceWorkers: 'block'` — the app registers its service worker in dev too, and its fetches bypass `page.route`, so the stubs never fire and the app redirects to `/login`.
- iOS (`ios/`): `xcodebuild test` clones the destination simulator for parallel testing and leaves the original shut down — `xcrun simctl boot <UDID>` again before `simctl install`/`launch`/screenshots.
- iOS unit tests with the stub `URLProtocol` (`ios/BabyTabsTests/StubURLProtocol.swift`): never wait unbounded for a stubbed request — a stub that never answers hangs `xcodebuild` with no output; bound the loop and add `.timeLimit`.
- iOS String Catalog: give every key an explicit `en` unit, or no `en.lproj` is built and English lookups can fall back to another table.
- iOS XCUITest: pin the UI language per launch with `app.launchArguments += ["-babytabs-locale", "en"]` (UserDefaults argument domain); it doesn't touch the stored choice.
- `docker compose -p <name> run -d …` containers survive `docker compose -p <name> down`; remove them with `docker rm -f <id>` first.
- Factory GitHub token: `gh pr checks`, check-runs and statuses return 403; read CI through the Actions API instead: `gh api repos/<owner>/<repo>/actions/runs?head_sha=<sha>`, `…/actions/runs/<id>/jobs`, `…/actions/jobs/<id>/logs` (add `--allow-escape-sequences`), and `gh run download <id> -n ios-tests.xcresult` for the failing iOS bundle.
- iOS e2e: request-code allows 5 per minute per IP, so wait a minute between `ios/scripts/e2e-test.sh` runs; give every new e2e test its own email address.
- iOS UI tests: launch with `-babytabs-reset-session` (Debug builds) to start signed out; the simulator keeps the auth cookie between launches.
- iOS unit tests: seed a stub's cookie storage with `setCookie(_:)`; `setCookies(_:for: nil, mainDocumentURL: nil)` crashes the test host and every test in the run reports a SEGV.
- The dev backend serves the PWA from `backend/BabyTabs.Api/wwwroot` only if it existed when the backend started: run `npm run build` in `frontend/` first, or restart the backend container after building (`GET /` answers 500 otherwise).
- iOS XCUITest that signs in for a later `simctl launch` to reuse: press Home before the test ends; the app writes its auth cookie to disk lazily and the session is lost otherwise.
- iOS XCUITest: once signed in, the app adopts the account's server `language` over `-babytabs-locale`; for a Swedish screenshot set it with `PATCH /auth/me` first.
- iOS SwiftUI accessibility: a `GridRow`'s modifiers land on every cell, and an `accessibilityIdentifier` on a container overrides its children's unless it is `.accessibilityElement(children: .contain)`; check identifiers in the XCUITest hierarchy dump.
- iOS UI tests launch with `-babytabs-saved-delay 4` (Debug only) so a Saved confirmation stays long enough to read; it returns to Today after 1 s otherwise.
- iOS e2e with port 8080 taken: `BABYTABS_PORT=<free> docker compose -p <name> up -d`, then run `ios/scripts/e2e-test.sh` with the same `BABYTABS_PORT` and `COMPOSE_PROJECT_NAME=<name>` (it follows that project's backend log for login codes).
- iOS XCUITest context menus: after `press(forDuration:)`, wait ~1 s for the menu to settle before tapping an item, or the tap is dropped and the menu stays open.
- iOS XCUITest SwiftUI alerts: a button's query matches twice (nested elements); use `app.alerts.buttons["<id>"].firstMatch`.
- iOS Swift Charts: feed domains and tick values from the ported scale types (`WeightChartScale`, `DailyDurationChartScale`), never automatic ones; Swift Charts hides an axis label that overhangs the plot even with `collisionResolution: .disabled`, so the weight chart draws its date labels in a `chartOverlay`.
- iOS e2e: request-code is also limited per address; an account that has had ~5 codes (seed + test runs) answers 429 and the UI test stalls on "no code screen" — seed a fresh one.
- iOS XCUITest compact `DatePicker`: tap it to open the calendar, match the day button on both "13 December" and "December 13" (the label follows the simulator region), tap "Next Month" if needed, then close with `app.buttons["PopoverDismissRegion"]`.
- iOS XCUITest log sheets and drawers: close one by tapping Today above it (`dismissSheet` in `E2ESupport.swift`); a swipe from mid-screen doesn't drag the sheet. Today's elements stay in the query tree under a sheet, so scope a query that both have (`errorMessage`) to `runningDrawer`/`logSheet`.
- iOS XCUITest on a SwiftUI `List`: rows far off screen aren't in the hierarchy (not even `exists`); call `scrollTo(_:in:)` from `E2ESupport.swift` before querying or tapping them.
- iOS SwiftUI `List` rows: a row holding several buttons fires all of them on a tap; give each `.buttonStyle(.borderless)` or its own row.
- iOS SwiftUI `List`: a `Label` icon drops the custom diaper symbol (`EventKind.diaper.image`); put the image in an `HStack` with an explicit font.
- iOS SwiftUI `List`: text in a row with a zero leading `listRowInsets` loses the first letter of each line; use `clearRow()` (inset) for text, `clearRow(edgeToEdge: true)` only for buttons and grids.
