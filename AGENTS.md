# Agent notes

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
