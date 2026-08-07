# BabyTabs product

BabyTabs is a mobile-first PWA for parents and caregivers to record a baby's daily care quickly,
especially during the newborn period. It is designed for a shared household: authenticated members
can use the same baby record and see who logged each event.

## Current product scope

### Tracking and history

The Today screen and timeline provide the daily record. The app supports:

- sleep sessions, including an active sleep timer;
- bottle feeds with an amount;
- breastfeeding sessions with left/right segments and a suggested next side;
- diaper changes (pee, poop, both, or empty, with size where applicable);
- weight entries and weight history/chart;
- a daily vitamin D dose; and
- editing and deleting recorded events.

Timers are server-authoritative: the app renders elapsed time from persisted timestamps rather than
using browser state as the source of truth.

### Household and settings

Users can sign in, create or join a household by invite code, add babies, and share the household's
timeline. Timeline entries identify the household member who recorded them.

Settings cover account details, household membership and invites, baby profiles, and household
tracking preferences.

### PWA and persistence

BabyTabs is installable as a standalone PWA with an app-shell service worker and application icons.
It is served as a static SvelteKit frontend by the .NET application. Product data is persisted in
SQLite on mounted local storage so it survives reloads and new browser sessions.

## Product principles

- Fast, low-friction logging with useful defaults for tired caregivers.
- A clear shared record that remains correct after reload or across devices.
- A dark, mobile-oriented interface with large, understandable actions.

## Deferred work

The remaining planned work is limited to the accessibility audit and Playwright end-to-end coverage
listed in the [active roadmap](./active-roadmap.md).
