# Styling & Design Tokens

Source-of-truth mockups live in `frontend/design_handoff_babytabs/` (see its `README.md`). Don't
invent new colors, radii, or spacing values that aren't already implied by that handoff without
checking it first.

## Design tokens

All colors, radii, and the font stack are CSS custom properties defined once in
`src/lib/styles/global.css` (`--color-*`, `--radius-*`, `--font-family`). Always reference tokens
(`var(--color-sage)`) in component `<style>` blocks — never hardcode a hex value that already has
a token, and never hardcode a new hex value without adding it as a token in `global.css` first if
it's meant to be reused.

The app is **dark-mode only** by design (`--color-bg: #15171a` etc. in `:root`, no light-mode
media query or toggle) — don't add light-mode variants unless explicitly asked.

## Layout conventions

- Screens are full-height flex columns (see any `.screen`/`.content` class) — `body { height: 100% }`
  is set globally in `global.css`.
- Prefer component-scoped `<style>` over any global utility classes; the codebase has no
  Tailwind/UnoCSS-style utility layer and shouldn't gain one without an explicit decision.
- Border radii come from the `--radius-*` tokens (`--radius-card`, `--radius-field`,
  `--radius-pill`) rather than ad-hoc pixel values, so cards/fields/buttons stay visually
  consistent.
