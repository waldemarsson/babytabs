# Active roadmap

Only the following deferred work remains on the active roadmap.

## R10 — Accessibility audit

**Goal:** Audit the shipped Today screen, onboarding, settings, and all tracking flows for
accessible mobile and keyboard use.

**Deliverables:**

- Check contrast, focus visibility, target size, semantic labels, and screen-reader names on all
  interactive controls.
- Verify every flow is usable with keyboard navigation and that form errors and status messages are
  announced appropriately.
- Confirm the dark interface meets the product's theme and accessibility requirements; implement
  any corrections found by the audit.
- Add or update focused accessibility-oriented tests where they can prevent regressions.

**Gate:** A documented keyboard-only pass through onboarding and each tracking flow succeeds, and
an automated accessibility scan (for example axe or Lighthouse) reports no critical violations.
Existing accessibility-oriented tests are useful regression coverage, but do not replace this
whole-product audit.

## R12 — Playwright end-to-end suite

**Goal:** Commit browser-level regression coverage for the shared-household journey instead of
relying on ad-hoc manual or throwaway scripts.

**Deliverables:**

- Add `@playwright/test` and a CI-friendly headless configuration that runs against the built app
  and local SQLite-backed stack.
- Add a committed spec under `frontend/e2e/` (or an equivalent location) covering two users: sign
  in, create a household, add a baby, invite and join the second user, view the shared Today
  record, and verify persistence after reload.
- Document the local command and prerequisites for running the suite.

**Gate:** `npx playwright test` passes locally, and the committed suite covers the complete
two-user onboarding, sharing, and reload-persistence path.
