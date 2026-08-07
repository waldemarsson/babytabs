# Handoff: BabyTabs — Baby Tracking PWA

## Overview
BabyTabs is a mobile-first PWA for tracking a newborn's sleep, feeding (bottle + breastfeeding with breast-side recommendation), and diaper changes, shared between two caregivers in a household. Full product requirements are in `uploads/mvp.md` in the design project — this handoff covers the UI design only.

Target implementation stack (per the product doc, as of this handoff): SvelteKit frontend, .NET backend, PostgreSQL (Neon), Cloud Run hosting, installable PWA. Persistence has since moved to SQLite and hosting to a container image pulled by a NAS — see `docs/architecture.md` for the current stack.

## About the Design Files
The bundled file `Baby Tracker.dc.html` is a **design reference built in HTML** — a set of static, high-fidelity mockups showing every screen, state, and flow, viewed inside iPhone device frames on a pannable canvas. It is not production code. Your task is to **recreate these designs as real Svelte components** in the SvelteKit codebase, using Svelte's component model, routing, and stores/state patterns — not to port the HTML/inline-style markup directly.

The mockup file is organized into rounds (in reverse-chronological order at the top of the file — newest round first):
- **Round 5**: App icon showcase
- **Round 4**: Full timeline, edit event, empty state, offline state, PWA install prompt
- **Round 3**: Settings home, Account, Household, Babies list, Edit baby
- **Round 2**: Quick-action flows — Diaper, Bottle, Sleep, Breastfeed
- **Round 1**: Today screen — three explored directions. **1a "Stacked Cards" is the FINAL chosen direction** (marked with a "Final" badge). 1b and 1c are earlier explorations kept for reference only — do not implement them.

Open the HTML file in a browser to see everything full-size; each screen sits inside an iPhone frame at 402×874 CSS px.

## Fidelity
**High-fidelity.** Colors, type sizes, spacing, and copy are final and should be recreated precisely. Where a screen shows placeholder data (e.g. "Elsa", "Maya", "7F3K-9Q2Z"), treat the data as illustrative — wire it to real state — but keep the visual treatment.

## Design Tokens

### Colors (dark theme — this is the only theme designed; app is dark-first per product requirements)
- Background (page): `#15171a`
- Card surface: `#1e2124`
- Card surface (alt / secondary stat blocks): `#262a2e`
- Divider: `rgba(255,255,255,0.06)` to `rgba(255,255,255,0.1)` depending on context
- Primary text: `#f3f2ef`
- Secondary text: `#9ba0a6`
- Muted/tertiary text: `#787d82`
- Disabled text: `#565b60`
- **Accent — sage** (primary actions, sleep, brand): `#8fb8a8`
  - Text-on-sage (always dark, for contrast): `#12201a`
  - Darker sage (icon cap/shadow tone): `#5f8a79` / ticks `#4d7566`
  - Sage tint background (banners): `rgba(143,184,168,0.12)`, border `rgba(143,184,168,0.35)`
- **Accent — peach** (feed/bottle, secondary accent, "logged moment" pops): `#e3a072`
  - Text-on-peach (dark): `#2b1a10`
  - Peach tint background: `rgba(227,160,114,0.12)`, border `rgba(227,160,114,0.35)`
- **Danger** (destructive actions — log out, leave household, remove, delete): `#c9776b`
  - Danger button fill: `rgba(201,119,107,0.12)`, border `rgba(201,119,107,0.4)`
  - Disabled danger (e.g. "Delete household" when not applicable): border `#262a2e`, text `#4a3530`
- Diaper "pee" indicator: `#8aa6d9` (dusty blue)
- Diaper "poop" indicator: `#a9865f` (warm brown)
- Baby avatar palette options (user-selectable in Add/Edit baby): sage `#8fb8a8`, peach `#e3a072`, dusty blue `#8aa6d9`, lavender `#c99bd6`

Only ONE light theme exists conceptually (not designed) — the product doc requires dark mode support; light mode would need equivalent tones derived from these (not designed in this pass — flag to design if needed).

### Typography
- Font family: **Inter** (Google Fonts), fallback `-apple-system, system-ui, sans-serif`
- Weights used: 400, 500, 600, 700, 800
- Scale used across screens (approximate, px):
  - Screen titles: 22–24px / weight 800
  - Card hero text ("Elsa is awake"): 20–24px / weight 700
  - Body/value text: 14.5–16.5px / weight 600–700
  - Secondary/meta text: 12.5–14px / weight 400–600
  - Micro labels (uppercase, letter-spacing 0.05–0.08em): 10.5–13px / weight 700
  - Buttons: 14.5–15.5px / weight 700

### Spacing & shape
- Screen horizontal padding: 20–22px
- Card border radius: 20–28px (large, soft, "playful" feel)
- Pill/button border radius: 999px (full pill) for primary actions; 14–20px rounded-rect for grid/tile buttons
- Quick-action button grid: 3 columns, 10px gap
- Standard vertical rhythm between stacked cards: 16px

## Screens / Views

### 1. Today screen (1a — FINAL)
**Purpose:** primary landing screen; answers "what's baby doing, what happened last, what do I log next."
**Layout:** single column, top to bottom:
1. Header row: greeting ("Good evening") + baby name (20px/700) on left, circular avatar initial (36px) on right.
2. Hero status card (`#1e2124`, radius 28, padding 22): icon badge (40px circle, sage-tinted bg) + "Elsa is awake" (20/700) + "Awake for 1h 24m" (14px, secondary) + divider + "Last sleep" row.
3. Two-up stat row: "Last feed" / "Last diaper" mini cards (`#262a2e`, radius 20), each with uppercase micro-label, value, and relative time.
4. Breast recommendation banner (sage-tinted, bordered, radius 20): "Suggested next breast" label + big "Right" value + L/R toggle chips (unselected = outlined circle, selected = filled sage circle with dark text).
5. Quick actions: 3-column grid — Start/Stop Sleep (filled sage when primary), Feed, Diaper (both `#262a2e` fill with icon + label).
6. Today timeline preview: "Today" heading + "See all" link (sage), then 4 rows — each row: time (12.5px muted, 42px fixed width) + small colored icon badge (26px circle, tinted by event type) + description + small avatar-initial chip (22px, showing who logged it).

**States to implement:**
- Empty (4c): hero card replaced with a centered "Nothing logged yet today" prompt inside the same card shape; quick actions unchanged; no timeline section.
- Offline (4d): a dismissable warning banner above the header (`rgba(201,119,107,0.14)` bg, bordered) reading "You're offline. Reconnect to start or stop timers."; the Sleep quick-action is visually disabled (40% opacity, muted icon/label) while Feed/Diaper remain active (offline restriction applies only to timers per product spec section 12.3).
- Sleeping active state and active breastfeeding state reuse the hero card pattern — see flows below.

### 2. Onboarding flow (magic-link auth → household → baby)
Sequential full screens, centered content, same dark background:
1. **Sign in**: app icon mark (72px) + "Sign in to BabyTabs" (24/800) + subcopy + email field (`#1e2124` pill-ish rounded-16 input) + "Send magic link" primary button.
2. **Check your email**: envelope icon in a `#262a2e` circle (72px) + "Check your email" + "We sent a magic link to {email}..." + "Resend link" (sage) + "Use a different email" (muted) text actions.
3. **Your name** (first-login only): "What should we call you?" + "First name" text field + "Continue" button.
4. **Set up household**: two large tappable option rows (`#1e2124`, radius 22, icon + title + subtitle + chevron): "Create a new household" / "Join with an invite code".
5a. **Add baby** (create path): centered color-filled initial avatar (68px) + "Baby's name" field + "Birth date" field (segmented month/day/year, first segment emphasized) + "Avatar color" row of 4 tappable color swatches (34px circles, selected = ring) + "Add baby" button.
5b. **Invite partner** (create path, after baby added): "Invite your partner" + big invite-code display card (`#1e2124`, radius 24, code in 30px/800 sage monospace-style letterspacing) + "Share code" primary + "Copy code" text + "Skip for now" muted text.
6. **Enter code** (join path, alternate to 5a/5b): 6 individual character boxes (38×46px, `#1e2124`, one shown focused with sage border) + "Join household" primary button.

### 3. Quick-action flows (each ends on a "Saved" confirmation screen — checkmark icon, tinted circle matching the event's accent color, summary line, "Undo"/"Edit" + "Back to Today" text actions)
- **Diaper**: sheet with back chevron + "Elsa · now" context row, "Log diaper" title, 2×2 grid of large option cards (Pee/Poop/Both/Nothing, each with a colored circular glyph), "Add note" text link. → Saved.
- **Bottle**: same header pattern, "Log bottle" title, 2×2 grid of amount buttons (30/60/90/120 ml — selected one filled peach), "Custom amount" row, "Save" primary button. → Saved.
- **Sleep**: active-sleeping full screen (centered concentric circle icon, "Elsa is sleeping", "Started 32 min ago", full-width "Stop sleep" primary button pinned to bottom) → Saved (nap summary with duration + time range).
- **Breastfeed** (4 steps): (1) feed-type picker — "Breast" (highlighted/bordered) vs "Bottle" option cards; (2) side picker — suggested-start banner + "Start Left"/"Start Right" buttons (suggested side filled sage, other outlined); (3) active session — "Breastfeeding" title, total-time subline, big current-side/timer card, "This session" breakdown list (side + duration rows), bottom action row "Switch to {other side}" (secondary) + "Finish" (primary sage); (4) Saved confirmation.

### 4. Account, household & babies (reached via a Settings home screen)
- **Settings home**: user identity row (avatar + name/email), grouped list card with rows for Account / Household (shows member count) / Babies (shows count), each with icon, label, optional trailing value, chevron.
- **Account**: avatar, Name field, Email field (read-only, "Verified" tag — no password, magic-link only), Language field (value + chevron, opens picker), Timezone field (value + chevron), "Save changes" primary button, "Log out" as a full-width outlined danger button at the bottom.
- **Household**: member list — each row has avatar, name, "(you)" tag where relevant, join date; the admin's row shows an "Admin" pill badge; non-admin rows show a "Remove" danger text action (admin-only capability). Invite-code card with "Share code" and "Rotate code" actions. Bottom: "Leave household" outlined danger button, plus a disabled-styled "Delete household" button with helper text "Only available when you're the sole member" (i.e. only enabled for the admin when they are the last remaining member).
- **Babies list**: card per baby (avatar, name, "Born {date} · {age}", chevron to edit) + dashed "+ Add baby" affordance card.
- **Edit baby**: same fields as Add baby (name, birth date, avatar color) pre-filled, "Save changes" primary + "Remove baby" outlined danger button.

### 5. Timeline & event editing
- **Full timeline (day view)**: back chevron + date switcher (prev/next chevrons around "Today, Jul 3" + a disabled forward chevron when on today), 3-up daily stat summary (slept / feeds / diapers counts), full scrollable list of the day's events (same row pattern as Today's preview) — the currently-hovered/active row shows a pencil-icon edit affordance (26px circular button, sage-tinted) instead of the person-avatar chip.
- **Edit event** (generic, shown for a diaper event but pattern applies to all types): modal-style screen — Cancel / title / Save text actions in header, event-type segmented control (4 options for diaper), Time field, Note field, "Delete event" outlined danger button pinned to bottom.

### 6. PWA install prompt
Bottom-sheet style card anchored to the bottom of the screen (`#23262a`, radius 26, drop shadow): app icon (52px) + "Add BabyTabs to Home Screen" + subcopy, action row with "Add to Home Screen" primary + "Not now" secondary/muted button.

## Interactions & Behavior
- All timer-backed actions (Sleep, Breastfeeding) are **server-authoritative**: the client never runs its own countdown as source of truth — see product doc §4.2/§12. UI should poll/subscribe and render elapsed time from server timestamps only.
- Breast-side suggestion logic is defined precisely in product doc §8.4 (recommend the side with less total time in the last completed session; tie-break to the opposite of that session's starting side).
- Offline: starting/stopping a timer while offline should be blocked client-side with the banner copy specified above (§12.3 of the product doc) — bottle and diaper logging (non-timer events) are not restricted offline in this design.
- Household admin permissions (member removal, invite-code rotation, household deletion) are new requirements layered on top of the base product doc — deletion should only be actually enabled when the admin is the sole remaining member; removal/rotation are admin-only actions.
- Danger actions (Log out, Leave household, Remove baby, Delete event) are all rendered as explicit outlined buttons (not plain text links) per latest design decision — do not regress to text-only affordances.
- Every quick-action flow ends on a brief "Saved" confirmation screen before returning to Today; each confirmation offers an "Undo" (destructive-adjacent flows) or "Edit" (timed flows) text action alongside "Back to Today".

## State Management (suggested)
- Auth/session state: current user (name, email, language, timezone), magic-link pending state.
- Household state: household id, members list (id, name, avatar, role/admin flag, joined date), invite code.
- Babies state: list of babies (id, name, birthdate, avatar color).
- Today/event state: active sleep event (nullable), active breastfeed event (nullable, with segments), last completed sleep/feed/diaper summaries, today's event list, online/offline connectivity flag.
- All timer displays should derive from a `now` tick (e.g. 1s interval) combined with server-provided start timestamps — never store an authoritative duration client-side.

## Assets
- `icon.png` — the app icon (1024×1024, transparent corners pre-rounded to iOS super-ellipse). Concept: a cream baby bottle with sage neck-band and dark-sage measurement ticks, on a sage background. Use this as the source for the PWA manifest icons (generate the required sizes: 192, 512, maskable variant, etc.) and any favicon.
- No other image assets are used — all icons in the UI are simple inline SVG glyphs (circles/rects) drawn to match the palette above; recreate them as small SVG or icon-font glyphs in the codebase rather than reusing the inline markup verbatim.

## Files
- `Baby Tracker.dc.html` — the full design reference (all rounds/screens described above), viewable directly in a browser.
- `icon.png` — the app icon source file.
