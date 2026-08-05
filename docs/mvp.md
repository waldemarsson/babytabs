# MVP Product Document: Baby Tracking PWA

## 1. Product Summary

This MVP is a **mobile-first Progressive Web App** for tracking a baby’s daily care during the newborn period.

The first version focuses only on:

- **Sleep**
- **Feeding**
- **Diaper changes**

The app should be extremely fast to use, reliable on mobile, and suitable for exhausted parents using it one-handed at night.

The MVP intentionally excludes:

- Medication tracking
- Notifications
- Export
- Growth tracking
- Charts
- Sleep recommendations
- Offline sync
- Native iOS/Android apps

---

## 2. MVP Goal

The MVP should help parents answer these questions quickly:

```text
When did the baby last sleep?
When did the baby last eat?
Which breast should we start on next?
When was the last diaper change?
Was the last diaper a small or large pee, poop, or both — or empty?
What has happened today?
Did my partner already log it?
```

The guiding principle:

> **Track the essential newborn routine in as few taps as possible.**

---

## 3. Target Users

### Primary Users

- New parents
- Two-parent households
- Parents sharing baby-care responsibilities

### Secondary Users

- Occasional caregivers
- Grandparents
- Babysitters

Secondary caregivers are not a priority for the first MVP, but the data model should not prevent adding them later.

---

## 4. Core Product Principles

### 4.1 Fast at 03:00

The app must be usable when the parent is tired, holding a baby, and half-awake.

Design implications:

- Large buttons
- Minimal typing
- Defaults to “now”
- One-handed use
- Dark mode
- Clear current state
- No unnecessary screens

### 4.2 Server-Authoritative State

Because this is a PWA and background execution is limited, the client should not own timer state.

The backend owns:

- Sleep start time
- Sleep stop time
- Breastfeeding segment start time
- Breastfeeding segment stop time
- Active timer state

The frontend only displays elapsed time based on timestamps returned by the server.

Principle:

> **The frontend does not run timers as source of truth. It only renders elapsed time.**

### 4.3 Simple but Realistic Domain Model

Sleep is simple.

Feeding and diapers need slightly more structure.

- Sleep: start/stop
- Bottle feed: amount
- Breastfeed: one session with one or more breast segments
- Diaper: `pee` and `poop` booleans plus a size for non-empty diapers

---

## 5. MVP Feature Scope

### 5.1 Included

#### Baby Profile

Minimal fields:

```text
Baby name
Birth date
Optional avatar/color
```

#### Household Sharing

Required for MVP.

Users should be able to:

- Create a household
- Invite a partner
- Share the same baby timeline
- See who logged an event

#### Today Screen

The main screen of the app.

Should show:

- Current baby status
- Last sleep
- Last feed
- Suggested next breast
- Last diaper
- Quick action buttons
- Today’s timeline

#### Timeline

The app is fundamentally an event log.

Events:

```text
Sleep
Feed
Diaper
```

Timeline should be reverse chronological.

Example:

```text
15:42  Bottle 90 ml
15:10  Diaper · Small pee
14:05–15:00  Slept 55 min
13:40  Breastfed 18 min · L 10 / R 8
```

### 5.2 Excluded from MVP

Do not build in the first version:

```text
Medication
Notifications
Push notifications
Cloud Tasks
Export
PDF reports
Charts
Growth tracking
Temperature tracking
Sleep coaching
Nap prediction
Pumping
Solids
Milk inventory
Offline sync
Payments
AI features
Native mobile app
```

---

## 6. Functional Requirements

### 6.1 Sleep Tracking

#### Description

Sleep is a timed event with a start and stop.

#### User Actions

Users can:

- Start sleep
- Stop sleep
- Add sleep manually
- Edit a sleep event
- Delete a sleep event

#### Sleep Event Behavior

When the user taps `Start sleep`:

```text
Server creates an open sleep event.
endTime = null
```

When the user taps `Stop sleep`:

```text
Server closes the active sleep event.
endTime = server timestamp
```

#### Active Sleep

A sleep event is active when:

```text
type = sleep
endTime = null
```

Only one active sleep event should be allowed per baby.

#### UI Examples

If baby is awake:

```text
Elsa is awake

Awake for 1h 24m
Last sleep: 55 min nap ended at 15:00

[Start sleep]
```

If baby is sleeping:

```text
Elsa is sleeping

Started 32 min ago

[Stop sleep]
```

---

## 7. Feeding Tracking

Feeding has two types:

```text
Breastfeeding
Bottle feeding
```

---

## 8. Breastfeeding

### 8.1 Description

A breastfeeding event represents one feeding session.

One breastfeeding session can contain multiple breast segments.

Example:

```text
Session starts on left breast
Baby feeds for 8 minutes
Parent switches to right breast
Baby feeds for 6 minutes
Session ends
```

This should be stored as one feed event with two segments.

### 8.2 Breastfeeding Data Model

Conceptual model:

```ts
type BreastSide = "left" | "right";

type BreastSegment = {
  side: BreastSide;
  startedAt: string;
  endedAt?: string | null;
};

type BreastFeedData = {
  feedType: "breast";
  recommendedStartSide?: BreastSide | null;
  segments: BreastSegment[];
};
```

Example stored event:

```json
{
  "type": "feed",
  "feedType": "breast",
  "recommendedStartSide": "right",
  "segments": [
    {
      "side": "right",
      "startedAt": "2026-07-02T12:00:00Z",
      "endedAt": "2026-07-02T12:08:00Z"
    },
    {
      "side": "left",
      "startedAt": "2026-07-02T12:08:00Z",
      "endedAt": "2026-07-02T12:16:00Z"
    }
  ]
}
```

### 8.3 Starting a Breastfeeding Session

When the user taps `Feed`, show:

```text
Breast
Bottle
```

When the user selects `Breast`, show:

```text
Suggested start: Left

[Start Left]
[Start Right]
```

The suggested side should be visually emphasized, but the user must always be able to choose either side.

### 8.4 Breast Recommendation Logic

Use the **Better MVP rule**:

> Recommend the breast with less total feeding time in the previous completed breastfeeding session.

Rules:

1. If no previous breastfeeding session exists:
   - Return no suggestion.
2. If previous session only used left:
   - Recommend right.
3. If previous session only used right:
   - Recommend left.
4. If both sides were used:
   - Recommend the side with less total feeding time.
5. If both sides were used for equal time:
   - Recommend the opposite of the previous session’s starting side.

Example:

```text
Previous session:
Left 12 min
Right 4 min

Suggested next start:
Right
```

Example:

```text
Previous session:
Left 8 min
Right 8 min
Previous start side:
Left

Suggested next start:
Right
```

Pseudo-code:

```ts
function recommendBreast(lastCompletedBreastFeed?: BreastFeedData): "left" | "right" | null {
  if (!lastCompletedBreastFeed?.segments?.length) {
    return null;
  }

  const leftMs = totalDuration(lastCompletedBreastFeed.segments, "left");
  const rightMs = totalDuration(lastCompletedBreastFeed.segments, "right");

  if (leftMs < rightMs) return "left";
  if (rightMs < leftMs) return "right";

  const firstSide = lastCompletedBreastFeed.segments[0].side;
  return firstSide === "left" ? "right" : "left";
}
```

Only completed breastfeeding sessions should be used for recommendations.

Active breastfeeding sessions should be ignored.

### 8.5 Active Breastfeeding Event

When breastfeeding starts, the server should immediately create an open feed event.

Example:

```json
{
  "type": "feed",
  "feedType": "breast",
  "startTime": "2026-07-02T14:00:00Z",
  "endTime": null,
  "data": {
    "recommendedStartSide": "right",
    "segments": [
      {
        "side": "right",
        "startedAt": "2026-07-02T14:00:00Z",
        "endedAt": null
      }
    ]
  }
}
```

The frontend displays a live timer by calculating:

```text
current time - segment.startedAt
```

But the frontend timer is display-only.

### 8.6 Switching Breast

When the user taps `Switch to Left`, the server should:

1. Close the current open segment.
2. Add a new segment for the new side.
3. Return the updated event.

Example after switching:

```json
{
  "feedType": "breast",
  "segments": [
    {
      "side": "right",
      "startedAt": "2026-07-02T14:00:00Z",
      "endedAt": "2026-07-02T14:08:00Z"
    },
    {
      "side": "left",
      "startedAt": "2026-07-02T14:08:00Z",
      "endedAt": null
    }
  ]
}
```

### 8.7 Finishing Breastfeeding

When the user taps `Finish`, the server should:

1. Close the current open segment.
2. Set the event `endTime`.
3. Return the completed event.

### 8.8 Breastfeeding UI

Active breastfeeding screen:

```text
Breastfeeding

Total 14 min
Current: Left · 06:12

This session:
Right 8 min
Left 6 min

[Switch to Right]
[Finish]
```

Timeline item:

```text
14:00 Breastfed 17 min · R 9 / L 8
```

---

## 9. Bottle Feeding

### 9.1 Description

Bottle feeding is an instant event.

No active timer is needed.

### 9.2 Bottle Fields

Required:

```text
Amount in ml
Time
```

Optional:

```text
Notes
```

Default time should be now.

Since the app is primarily for European/Swedish use, default unit should be:

```text
ml
```

### 9.3 Bottle UX

When user selects bottle:

```text
Amount

[30 ml] [60 ml] [90 ml] [120 ml]
[Custom]

[Save]
```

Timeline item:

```text
15:42 Bottle 90 ml
```

Stored event example:

```json
{
  "type": "feed",
  "feedType": "bottle",
  "amountMl": 90
}
```

---

## 10. Diaper Tracking

### 10.1 Description

A diaper event records one of seven fixed outcomes:

```text
Small pee
Large pee
Small poop
Large poop
Small both
Large both
Empty
```

The data model uses booleans for contents and a size shared by all non-empty
contents. A `both` diaper therefore cannot have separate pee and poop sizes.

### 10.2 Diaper Data Model

```ts
type DiaperData = {
  pee: boolean;
  poop: boolean;
  size?: "small" | "large" | null;
  notes?: string;
};
```

`size` is persisted for every new non-empty diaper and is `null` for an empty
diaper. Existing persisted non-empty diapers without a `size` remain valid and
are read and edited as `small`; existing empty diapers remain empty.

Mapping:

```ts
const diaperOptions = {
  smallPee: {
    pee: true,
    poop: false,
    size: "small"
  },
  largePee: {
    pee: true,
    poop: false,
    size: "large"
  },
  smallPoop: {
    pee: false,
    poop: true,
    size: "small"
  },
  largePoop: {
    pee: false,
    poop: true,
    size: "large"
  },
  smallBoth: {
    pee: true,
    poop: true,
    size: "small"
  },
  largeBoth: {
    pee: true,
    poop: true,
    size: "large"
  },
  empty: {
    pee: false,
    poop: false,
    size: null
  }
};
```

Persisted diaper data example:

Small pee:

```json
{
  "type": "diaper",
  "pee": true,
  "poop": false,
  "size": "small"
}
```

### 10.3 Diaper UX

When user taps `Diaper`, show seven large buttons:

```text
[Small pee] [Large pee]
[Small poop] [Large poop]
[Small both] [Large both]
[Empty]
```

Optional secondary action:

```text
Add note
```

Fast path:

```text
Tap Diaper → Tap Small pee → Done
```

Timeline examples:

```text
15:10 Diaper · Small pee
13:40 Diaper · Large poop
11:15 Diaper · Small both
09:30 Diaper · Empty
```

### 10.4 Diaper Summary

Today summary should show:

```text
Diapers today
6 total
5 pee
2 poop
1 empty
```

Important:

```text
Both increments both pee and poop count, regardless of size.
Empty increments only empty count. Counts are not split by size.
```

---

## 11. Event Model

### 11.1 Generic Event Table

Use one generic `events` table for the MVP.

```sql
events
- id uuid primary key
- baby_id uuid not null
- type text not null
- start_time timestamptz not null
- end_time timestamptz null
- created_by_user_id uuid not null
- created_at timestamptz not null
- updated_at timestamptz not null
- deleted_at timestamptz null
- notes text null
- data jsonb not null
```

Allowed event types:

```text
sleep
feed
diaper
```

### 11.2 Why Generic Events?

Benefits:

- Simple timeline query
- Flexible data model
- Easy to add medication later
- Easy to add growth/temperature later
- Works well with PostgreSQL `jsonb`

### 11.3 Event Examples

#### Sleep

```json
{
  "id": "event-id",
  "type": "sleep",
  "startTime": "2026-07-02T12:00:00Z",
  "endTime": "2026-07-02T13:10:00Z",
  "data": {
    "source": "timer"
  }
}
```

#### Active Sleep

```json
{
  "id": "event-id",
  "type": "sleep",
  "startTime": "2026-07-02T12:00:00Z",
  "endTime": null,
  "data": {
    "source": "timer"
  }
}
```

#### Bottle Feed

```json
{
  "id": "event-id",
  "type": "feed",
  "startTime": "2026-07-02T15:42:00Z",
  "endTime": "2026-07-02T15:42:00Z",
  "data": {
    "feedType": "bottle",
    "amountMl": 90
  }
}
```

#### Breastfeed

```json
{
  "id": "event-id",
  "type": "feed",
  "startTime": "2026-07-02T14:00:00Z",
  "endTime": "2026-07-02T14:17:00Z",
  "data": {
    "feedType": "breast",
    "recommendedStartSide": "right",
    "segments": [
      {
        "side": "right",
        "startedAt": "2026-07-02T14:00:00Z",
        "endedAt": "2026-07-02T14:09:00Z"
      },
      {
        "side": "left",
        "startedAt": "2026-07-02T14:09:00Z",
        "endedAt": "2026-07-02T14:17:00Z"
      }
    ]
  }
}
```

#### Diaper

```json
{
  "id": "event-id",
  "type": "diaper",
  "startTime": "2026-07-02T15:10:00Z",
  "endTime": "2026-07-02T15:10:00Z",
  "data": {
    "pee": true,
    "poop": false,
    "size": "small"
  }
}
```

---

## 12. Active Timer Architecture

### 12.1 Core Decision

Do not rely on client-side background timers.

Instead, use active server-side events.

An active event is an event where:

```text
end_time is null
```

This applies to:

```text
Sleep
Breastfeeding
```

It does not apply to:

```text
Bottle
Diaper
```

### 12.2 Server-Authoritative Timestamps

The server should set timestamps for:

```text
Sleep start
Sleep stop
Breastfeed start
Breast switch
Breastfeed finish
```

The client may send optional manual timestamps later for editing/manual entry, but normal timer actions should use server time.

This avoids issues with:

- Incorrect client clocks
- Timezone errors
- PWA background limitations
- Browser suspension
- Multi-device inconsistencies

### 12.3 Offline Behavior

For MVP, offline timer actions should not be supported.

If offline, show:

```text
You're offline. Reconnect to start or stop timers.
```

Manual entry can be added later to recover missed events.

Offline sync should be postponed until after MVP.

---

## 13. Today Screen

### 13.1 Purpose

The Today screen is the primary screen.

It should answer:

```text
What is baby doing now?
What happened last?
What should I log next?
```

### 13.2 Suggested Layout

```text
Elsa is awake

Awake for 1h 24m

Last feed
42 min ago · Breast · L 10 / R 8

Suggested next breast
Right

Last diaper
1h 05m ago · Pee

Quick actions
[Start sleep] [Feed] [Diaper]

Today
15:42 Bottle 90 ml
15:10 Diaper · Small pee
14:05–15:00 Slept 55 min
13:40 Breastfed 18 min · L 10 / R 8
```

### 13.3 Quick Actions

Main buttons:

```text
Start sleep / Stop sleep
Feed
Diaper
```

If baby is sleeping:

```text
[Stop sleep] [Feed] [Diaper]
```

If breastfeeding is active:

```text
[Breastfeeding active]
[Switch side] [Finish]
```

---

## 14. Editing and Deleting

MVP should allow event correction.

Users can:

- Edit time
- Edit bottle amount
- Edit diaper type
- Edit notes
- Delete event

For breastfeeding, editing can be basic in MVP:

- Edit start/end time
- Edit segment durations later if needed

If detailed breastfeeding editing is too complex for MVP, allow delete and recreate.

---

## 15. API Outline

### 15.1 Baby and Household

```http
GET    /api/me

POST   /api/households
GET    /api/households/current
POST   /api/households/invite
POST   /api/households/join

POST   /api/babies
GET    /api/babies/{babyId}
```

### 15.2 Today and Timeline

```http
GET    /api/babies/{babyId}/today
GET    /api/babies/{babyId}/events?date=2026-07-02
```

### 15.3 Sleep

```http
POST   /api/babies/{babyId}/sleep/start
POST   /api/events/{eventId}/sleep/stop
```

### 15.4 Breastfeeding

```http
GET    /api/babies/{babyId}/feeds/breast/recommendation
POST   /api/babies/{babyId}/feeds/breast/start
POST   /api/events/{eventId}/feeds/breast/switch
POST   /api/events/{eventId}/feeds/breast/finish
```

Start payload:

```json
{
  "side": "right"
}
```

Switch payload:

```json
{
  "side": "left"
}
```

### 15.5 Bottle Feeding

```http
POST   /api/babies/{babyId}/feeds/bottle
```

Payload:

```json
{
  "amountMl": 90,
  "fedAt": null,
  "notes": null
}
```

If `fedAt` is null, server uses current timestamp.

### 15.6 Diapers

```http
POST   /api/v1/babies/{babyId}/diapers
```

Payload:

```json
{
  "pee": true,
  "poop": false,
  "size": "small",
  "changedAt": null,
  "notes": null
}
```

`size` is required for a non-empty diaper and must be `"small"` or `"large"`.
For an empty diaper, send `pee: false`, `poop: false`, and `size: null`.
If `changedAt` is null, server uses current timestamp.

The POST response, `GET /api/v1/babies/{babyId}/today` last-diaper response,
and `GET /api/v1/babies/{babyId}/events` diaper detail expose lowercase
`diaperType` (`"pee"`, `"poop"`, `"both"`, or `"empty"`) and `size`
(`"small"`, `"large"`, or `null` only for `"empty"`). `PATCH
/api/v1/events/{eventId}` accepts the same diaper fields when editing.

This pre-release change is made in place in `/api/v1`: diaper type/count use
`empty`, and diaper API projections include `size`.

### 15.7 Generic Event Management

```http
PATCH  /api/v1/events/{eventId}
DELETE /api/v1/events/{eventId}
```

---

## 16. Summary Calculations

### 16.1 Last Sleep

Latest completed or active sleep event.

If active:

```text
Baby is sleeping
Started X minutes ago
```

If completed:

```text
Last sleep ended X minutes ago
Duration Y minutes
```

### 16.2 Last Feed

Latest feed event, including:

```text
Bottle
Completed breastfeeding
Active breastfeeding
```

Display examples:

```text
Bottle 90 ml · 42 min ago
Breast · L 10 / R 8 · 1h ago
Breastfeeding active · Right 4 min
```

### 16.3 Suggested Next Breast

Use the latest completed breastfeeding session.

Do not use:

```text
Bottle feeds
Active breastfeeding sessions
Deleted sessions
```

### 16.4 Diaper Counts

For today:

```text
Total diapers = all diaper events
Pee count = events where pee = true
Poop count = events where poop = true
Empty count = events where pee = false and poop = false
```

Size does not affect these totals: total counts events, pee and poop each count
their respective contents (so both counts in each), and empty counts only empty
events.

---

## 17. Non-Functional Requirements

### 17.1 Mobile-First

The app should be designed primarily for mobile portrait mode.

Desktop support is nice, but not the priority.

### 17.2 PWA

MVP should include:

```text
Web app manifest
Installable app shell
App icon
Theme color
Basic service worker if needed
```

Do not build advanced offline sync for MVP.

### 17.3 Performance

Target:

```text
Today screen loads quickly
Quick actions complete in under 1 second on good connection
Minimal JavaScript
Minimal screen transitions
```

### 17.4 Accessibility

Basic accessibility requirements:

```text
Large tap targets
Good contrast
Text labels, not icons only
Keyboard-accessible forms
Screen-reader-friendly buttons
Dark mode
```

### 17.5 Privacy

The MVP stores sensitive baby-care data.

Minimum requirements:

```text
Authenticated access
Household-based authorization
No public baby profiles
No social features
No ads
No unnecessary analytics
```

---

## 18. Recommended Tech Stack

Based on current preference:

```text
Backend: .NET
Frontend: SvelteKit
Database: PostgreSQL
Hosting: Google Cloud Run
Database hosting: Neon (external managed Postgres, connection string via Secret Manager)
Client: PWA
```

For this MVP, skip:

```text
Cloud Tasks
Cloud Scheduler
Push notification infrastructure
Native app infrastructure
```

---

## 19. Suggested Implementation Order

### Phase 1: Foundation

```text
Set up repository
Set up .NET backend
Set up SvelteKit frontend
Set up PostgreSQL
Set up authentication
Create household model
Create baby profile
```

### Phase 2: Event Model

```text
Create events table
Implement generic event read/write
Implement Today endpoint
Implement timeline UI
```

### Phase 3: Diapers

```text
Add diaper quick action
Add seven fixed small/large pee, poop, and both choices plus empty
Show diaper event in timeline
Add diaper summary
```

Diaper is the simplest feature and a good first vertical slice.

### Phase 4: Bottle Feeding

```text
Add bottle feed form
Add quick amount buttons
Save bottle event
Show bottle event in timeline
Add bottle total today
```

### Phase 5: Sleep

```text
Start sleep
Stop sleep
Show active sleep
Show sleep duration
Show last sleep
```

### Phase 6: Breastfeeding

```text
Calculate breast recommendation
Start breastfeeding
Switch breast
Finish breastfeeding
Show active breastfeeding screen
Show breastfeeding summary in timeline
```

### Phase 7: Sharing and Polish

```text
Invite partner
Show who logged event
Basic edit/delete
Dark mode
PWA install
Mobile polish
```

---

## 20. MVP Acceptance Criteria

The MVP is successful when two parents can use it for one week and reliably answer:

```text
When did baby last sleep?
How long did baby sleep today?
When did baby last eat?
Was the last feed bottle or breast?
How much bottle milk today?
Which breast should we start on next?
When was the last diaper?
Was it a small or large pee, poop, or both — or empty?
What happened today?
Who logged each event?
```

---

## 21. Future Features After MVP

Only consider these after the MVP is stable and used in real life.

### Phase 2 Candidates

```text
Manual backdating improvements
Offline read cache
Optimistic UI
Undo last action
Basic charts
More detailed breastfeeding editing
Better caregiver invites
Multiple babies
```

### Phase 3 Candidates

```text
Medication tracking
Notifications
Export
Growth tracking
Temperature tracking
Pediatrician report
Nap/feed prediction
Internationalization
```

---

## 22. Final MVP Definition

The MVP is:

> **A shared baby-tracking PWA for sleep, feeding, and diapers, optimized for fast one-handed logging and server-authoritative timers.**

The first version should do a small number of things very well:

```text
Start/stop sleep
Track bottle feeds
Track breastfeeding with breast switching
Recommend next breast
Track diapers as pee/poop booleans with a small or large size when non-empty
Show today’s timeline
Share with partner
```

Everything else can wait.
