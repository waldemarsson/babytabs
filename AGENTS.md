# Agent notes

- Screenshotting the frontend with stubbed API responses (Playwright `page.route`): create the context with `serviceWorkers: 'block'` — the app registers its service worker in dev too, and its fetches bypass `page.route`, so the stubs never fire and the app redirects to `/login`.
- iOS (`ios/`): `xcodebuild test` clones the destination simulator for parallel testing and leaves the original shut down — `xcrun simctl boot <UDID>` again before `simctl install`/`launch`/screenshots.
- iOS unit tests with the stub `URLProtocol` (`ios/BabyTabsTests/StubURLProtocol.swift`): never wait unbounded for a stubbed request — a stub that never answers hangs `xcodebuild` with no output; bound the loop and add `.timeLimit`.
- iOS String Catalog: give every key an explicit `en` unit, or no `en.lproj` is built and English lookups can fall back to another table.
- iOS XCUITest: pin the UI language per launch with `app.launchArguments += ["-babytabs-locale", "en"]` (UserDefaults argument domain); it doesn't touch the stored choice.
- `docker compose -p <name> run -d …` containers survive `docker compose -p <name> down`; remove them with `docker rm -f <id>` first.
- Factory GitHub token: `gh pr checks`, check-runs, statuses and Actions runs return 403; `gh pr view <pr> --json mergeStateStatus` is the only CI signal (`CLEAN` = passed or skipped, `UNSTABLE` = pending or failing).
- iOS e2e: request-code allows 5 per minute per IP, so wait a minute between `ios/scripts/e2e-test.sh` runs; give every new e2e test its own email address.
- iOS UI tests: launch with `-babytabs-reset-session` (Debug builds) to start signed out; the simulator keeps the auth cookie between launches.
- iOS unit tests: seed a stub's cookie storage with `setCookie(_:)`; `setCookies(_:for: nil, mainDocumentURL: nil)` crashes the test host and every test in the run reports a SEGV.
