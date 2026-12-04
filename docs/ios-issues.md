# BabyTabs iOS — Multica issues

One issue per milestone, in order. File the next one only after the previous one passed QA.
Every issue goes to the project with the workflow, column **Todo (Plan)**, unless it says otherwise.
Copy the title into the title field and everything inside the box into the description.

Before I1: merge PR #58 (the roadmap) and the I0 project to `main`.

---

## I0 check — Chores, assign to `Chores` (after you created and merged the Xcode project)

**Title:** Check that the iOS project builds and tests on the factory

```
Repo: waldemarsson/babytabs. No code change, no PR.

The owner created ios/BabyTabs.xcodeproj (iOS App, SwiftUI, Swift Testing, unit + UI test
targets, iOS 27). Check that it builds and its tests pass on the factory, per stack-swift.

Run from ios/:
1. xcodebuild -list
2. Create your own simulator, then
   xcodebuild test -scheme BabyTabs -destination "platform=iOS Simulator,id=<UDID>" \
     -derivedDataPath ~/.cache/derived-data/babytabs -resultBundlePath .evidence/tests.xcresult -quiet
3. The test counts from `xcrun xcresulttool get test-results summary`.
4. Install and launch the app, take a screenshot.
5. Delete your simulator.

Post each command's output and exit code, the counts and the screenshot. Set in_review.
```

---

## I1 — Foundation

**Title:** iOS foundation: CI, theme, strings, configuration, API client core

```
Repo: waldemarsson/babytabs, app in ios/. Milestone I1 of docs/ios-roadmap.md; read its
Decisions first, they are settled and not up for re-deciding.

Context
- Native SwiftUI client for the existing .NET API in backend/. The API stays unchanged.
- iOS 27 only, iPhone, Swift 6, SwiftUI, Swift Testing for unit tests, XCUITest for flows.
  No third-party packages.
- The PWA in frontend/ is the reference for behavior. The design handoff in
  frontend/design_handoff_babytabs/ (README.md + Baby Tracker.dc.html) is the reference for look:
  dark only, its tokens are final.
- API contract: docs/openapi.json (OpenAPI 3.1: every endpoint's request/response schemas,
  status codes, cookie auth and X-CSRF-TOKEN header; a backend test keeps it in step with the
  API). Write the client against it. docs/architecture.md explains the behavior behind it.
  All endpoints are under /api/v1. Dates are ISO-8601 UTC on the wire.

Scope
1. CI: a macOS job in .github/workflows/ci.yml (runs on pull_request to main) that builds and
   tests ios/ on a simulator, only when ios/** changes. Existing jobs unchanged.
2. Theme: the handoff's design tokens (colors, type, spacing, corner radii) as one SwiftUI theme.
   Dark appearance forced app-wide.
3. Strings: a String Catalog with en and sv. Copy the PWA's wording from
   frontend/src/lib/i18n/locales/{en,sv}.ts where a string exists there. Add a way to set the
   app language at runtime (the account's language will drive it from I2).
4. Configuration: API base URL. Debug default http://localhost:8080, Release
   https://babytabs.internal.example.com. An environment variable BABYTABS_API_URL overrides it
   at launch (for tests and for agents running the backend on another port).
5. API client core, hand-written Codable + URLSession:
   - Cookie session: the backend sets the babytabs_auth cookie; keep it in
     HTTPCookieStorage so it survives app restarts.
   - CSRF: every mutating request sends X-CSRF-TOKEN with the token from
     GET /api/v1/auth/antiforgery (fetched once, refetched when a request fails on it).
   - JSON dates ISO-8601 with fractional seconds; decoding tolerant of unknown fields.
   - Errors mapped to: signed out (401), rate limited (429), server error (5xx, including the
     502 from request-code), validation error (422 problem details with field errors),
     bad request (400: CSRF token rejected, or a body the server could not read),
     unreachable (no response).
6. Stockholm days: one helper that owns Europe/Stockholm calendar days, mirroring
   frontend/src/lib/app-timezone.ts and its tests (23- and 25-hour DST days, half-open ranges,
   YYYY-MM-DD for the date query parameter).
7. The app launches to a placeholder screen in the theme, showing the configured API URL and
   the result of GET /api/v1/health/live (anonymous, no DB work).

Done when
- Unit tests for the client against a stubbed URLProtocol: cookie kept, CSRF header sent on
  mutations, each error mapping, date decoding.
- Unit tests for the Stockholm helper with the same cases as app-timezone.test.ts.
- CI's macOS job runs and is green on the PR.
- Screenshot of the placeholder screen against the local backend showing health OK.

Running the backend on the factory
- `docker compose up -d` from the repo root starts the API on http://localhost:8080 with SQLite
  in a Docker volume. The frontend build isn't needed for the API.
- No Resend key is configured locally, so login codes are written to the backend log:
  `docker compose logs backend`.
- If port 8080 is taken by another run, publish another port, e.g.
  `docker compose -p bt-<n> run -d -p 18080:8080 backend`, and pass
  BABYTABS_API_URL=http://localhost:18080 to the app (simctl launch: SIMCTL_CHILD_BABYTABS_API_URL;
  XCUITest: app.launchEnvironment). Stop what you started when done.
- Plain HTTP to localhost: check App Transport Security allows it in Debug; don't loosen ATS
  for Release.
```

---

## I2 — Sign-in and onboarding

**Title:** iOS: sign in with email code and onboarding

```
Repo: waldemarsson/babytabs, app in ios/. Milestone I2 of docs/ios-roadmap.md. Builds on I1's
API client, theme and strings.

Scope (same behavior as the PWA: frontend/src/routes/login, onboarding/*, lib/auth.ts,
lib/post-login.ts, lib/guard.ts)
1. Sign in: email → POST /api/v1/auth/request-code → six-digit code → POST /api/v1/auth/verify.
   Show the backend's errors: 401 is one generic "wrong or expired code" message, 429 "too many
   attempts, wait", 502 "the code could not be sent".
2. After sign-in, route like the PWA's post-login: no name → name + language
   (PATCH /api/v1/auth/me, both fields every call); no household → create
   (POST /api/v1/households) or join by invite code (POST /api/v1/households/join); no baby →
   add the first baby (POST /api/v1/babies: name, birthDate, optional dueDate within 60 days of
   birthDate, avatarColor). Then a placeholder home screen.
3. The account's language (GET /api/v1/auth/me) sets the app language, as in the PWA.
4. Session survives an app restart (cookie from I1). Sign out (POST /api/v1/auth/logout) returns
   to sign-in. Any 401 later returns to sign-in.
5. Screens follow the handoff's onboarding/login designs.

Done when
- XCUITest of the full flow against the local backend: request code, read it from the backend
  log, verify, name + language, create household, add baby, home; numbered screenshots per step.
- XCUITest of join-by-invite-code with a second account.
- XCUITest or unit test: restart keeps the session; sign out clears it.
- Screenshots of the wrong-code and rate-limited messages.

Notes
- request-code is limited to 5 per minute per IP and 5 per 15 minutes per address: give each
  test its own email address, and don't request codes in loops.
- Codes are in `docker compose logs backend` (see I1's notes for running the backend).
```

---

## I3 — Today, read-only

**Title:** iOS: Today screen (read-only)

```
Repo: waldemarsson/babytabs, app in ios/. Milestone I3 of docs/ios-roadmap.md.

Scope (reference: the PWA's Today, frontend/src/routes/+page.svelte, lib/today-view-model.ts,
components TodayStatusPanel, StatusTile, TodaySummaryCard, Timeline; design: handoff Round 1a
"Stacked Cards", the final direction, and Round 4 timeline and empty state)
1. Today for the selected baby: status tiles, daily summary and the timeline, from
   GET /api/v1/babies/{babyId}/today?date= and GET /api/v1/babies/{babyId}/events?date= with the
   SAME Stockholm date for both.
2. Household tracking preferences decide which tiles and summary rows show (they come on
   GET /api/v1/households/current). They never block anything.
3. Running sleep and breastfeed sessions show elapsed time computed from server timestamps,
   ticking each second; never from local state.
4. Timeline grouping like the PWA (sleep segments under 15 minutes apart grouped, overnight
   sessions split at midnight with each day's share), who logged each entry.
5. Switch day (previous/next) and baby (when there are several). Pull to refresh. Empty state.

Done when
- Unit tests for the view model with the cases in today-view-model.test.ts.
- Screenshot of Today with seeded data (seed through the API) next to the PWA's Today for the
  same data: same figures, same entries.
- Screenshots of the empty state and of a running sleep.
```

---

## I4 — Quick logging

**Title:** iOS: log sleep, bottle, diaper and vitamin D

```
Repo: waldemarsson/babytabs, app in ios/. Milestone I4 of docs/ios-roadmap.md. Builds on I3's
Today.

Scope (reference: frontend/src/routes/log/{sleep,feed,diaper}, lib/sleep.ts, bottles.ts,
diapers.ts, vitamin-d.ts; design: handoff Round 2 quick-action flows)
1. Sleep: start (POST /api/v1/babies/{babyId}/sleep/start), stop
   (POST /api/v1/events/{eventId}/sleep/stop); a running sleep opens from Today.
2. Bottle with an amount (POST /api/v1/babies/{babyId}/feeds/bottle).
3. Diaper: pee, poop, both or empty, with size where the PWA asks for it
   (POST /api/v1/babies/{babyId}/diapers).
4. Vitamin D dose (POST /api/v1/babies/{babyId}/vitamin-d), and the household's warning time
   when today's dose is missing.
5. Start times and notes editable where the PWA allows them; same defaults as the PWA.
6. A saved confirmation like the PWA's; Today refreshes after each save.

Done when
- XCUITest per flow against the local backend, with a screenshot of Today showing the result.
- A sleep started from the PWA (or straight through the API) shows as running in the app, and
  stopping it in the app ends it for both.
- Screenshots of each validation error the backend can return for these forms.
```

---

## I5 — Breastfeeding

**Title:** iOS: breastfeeding sessions

```
Repo: waldemarsson/babytabs, app in ios/. Milestone I5 of docs/ios-roadmap.md.

Scope (reference: frontend/src/lib/breastfeed.ts, breastfeeding.ts, components
BreastStartButtons; backend/BabyTabs.Api/Feeds/BreastEndpoints.cs; design: handoff Round 2
breastfeed flow)
1. Start on the suggested side (GET /api/v1/babies/{babyId}/feeds/breast/recommendation) or
   the other one; switch, pause, resume, finish (POST /api/v1/events/{eventId}/feeds/breast/...).
2. Running session with per-side elapsed time from server segments; opens from Today; a session
   started in the PWA continues in the app and vice versa.
3. Duration and left/right split come only from segments, as on the server.

Done when
- XCUITest: start, switch, pause, resume, finish; screenshots per step; the finished entry's
  totals match what the PWA shows for it.
- Unit tests mirroring breastfeed.test.ts.
```

---

## I6 — Edit and delete

**Title:** iOS: edit and delete events

```
Repo: waldemarsson/babytabs, app in ios/. Milestone I6 of docs/ios-roadmap.md.

Scope (reference: PATCH /api/v1/events/{eventId} and DELETE in
backend/BabyTabs.Api/Events/EventEndpoints.cs; docs/architecture.md "PATCH partial-update
semantics" and "Breastfeed timing is edited through segments"; frontend/src/lib/
breastfeed-segments.ts; design: handoff Round 4 edit event)
1. Open any timeline entry to edit it. PATCH sends only changed fields; notes "" clears.
2. Breastfeed: edit the segments list (replaced wholesale), never start/end. Validate on the
   device with every rule breastfeed-segments.ts checks, in the same order, so the first error
   shown matches the PWA's. The server's extra rules (side, date range) surface as its errors.
3. Running sleep: start time editable as in the PWA.
4. Delete with confirmation.

Done when
- Unit tests for every segment rule, mirroring breastfeed-segments.test.ts.
- Screenshot of each segment error and of a successful edit on Today.
- XCUITest: edit a bottle amount, delete an event.
```

---

## I7 — Growth and charts

**Title:** iOS: weight entries and charts

```
Repo: waldemarsson/babytabs, app in ios/. Milestone I7 of docs/ios-roadmap.md.

Scope (reference: frontend/src/routes/growth, charts/{weight,breastfeeding,sleep},
lib/weight-chart.ts, weight-list.ts, daily-duration-chart.ts; endpoints in
backend/BabyTabs.Api/Growth/WeightEndpoints.cs, Feeds/BreastEndpoints.cs (history),
Sleep/SleepEndpoints.cs (history))
1. Log a weight (POST /api/v1/babies/{babyId}/weights); weight list with the baby's age at each measurement.
2. Charts with Swift Charts, three tabs like the PWA: weight, breastfeeding, sleep history.
   Same data and aggregation as the PWA's chart helpers.

Done when
- Unit tests mirroring weight-chart.test.ts, weight-list.test.ts, daily-duration-chart.test.ts.
- Screenshots of each chart and the weight list with seeded data, next to the PWA's.
```

---

## I8 — Settings and development

**Title:** iOS: settings and development leaps

```
Repo: waldemarsson/babytabs, app in ios/. Milestone I8 of docs/ios-roadmap.md.

Scope (reference: frontend/src/routes/settings/*, routes/development, lib/households.ts,
babies.ts, leap-schedule.ts, development-notes.ts, leaps.ts; design: handoff Round 3)
1. Account: name and language (PATCH /api/v1/auth/me), sign out.
2. Household: members, rotate invite code, leave, remove a member, delete the household, with the
   PWA's confirmations.
3. Babies: list, add, edit (PATCH requires every field), remove.
4. Tracking preferences (PUT /api/v1/households/current/preferences); Today follows them.
5. Development: the leap schedule and weekly notes (client-side catalogues, port them from
   leap-schedule.ts and development-notes.ts in both languages) and leap marks
   (GET, PUT /{leapNumber}, DELETE /{leapNumber} under /api/v1/babies/{babyId}/leaps).

Done when
- XCUITest per settings area with screenshots.
- Unit tests mirroring leap-schedule.test.ts and development-notes.test.ts.
```

---

## I9 — Unreachable server

**Title:** iOS: unreachable server and offline states

```
Repo: waldemarsson/babytabs, app in ios/. Milestone I9 of docs/ios-roadmap.md.

Scope (reference: docs/architecture.md §8 offline / unreachable-server behavior,
frontend/src/lib/reachability.ts, online.svelte.ts, components UnreachableScreen,
OfflineBanner)
1. Tell apart: no internet, versus internet but the API unreachable (WireGuard off), using the
   the same anonymous probe as the PWA (GET /api/v1/health/live).
2. Show the PWA's screens for each; retry and recover automatically when the API answers again.
3. No offline writes: nothing is queued.

Done when
- Screenshots of both states and of the recovery (stop and start the local backend for the
  unreachable case).
- Unit tests mirroring reachability.test.ts.
- A comment listing anything the PWA does that the app still doesn't, for the owner's parity call.
```
