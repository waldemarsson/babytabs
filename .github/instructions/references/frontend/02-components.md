# Component Conventions

Reference implementations: `src/lib/components/Button.svelte`, `TextField.svelte`.

## Props

Declare an explicit `interface Props` above the component and destructure it from `$props()` —
don't use inline object-literal prop types:

```svelte
<script lang="ts">
	interface Props {
		variant?: 'primary' | 'text' | 'text-muted' | 'danger';
		disabled?: boolean;
		onclick?: () => void;
		children: Snippet;
	}

	let { variant = 'primary', disabled = false, onclick, children }: Props = $props();
</script>
```

- Give optional props defaults in the destructure, not with `??` in the template.
- Two-way bound props use `$bindable()` (e.g. `TextField`'s `value = $bindable('')`), not a
  manually-wired `on:input` + exported getter.
- Reuse platform types instead of re-declaring them — e.g. `TextField`'s `autocomplete` prop is
  typed `HTMLInputAttributes['autocomplete']` rather than a hand-rolled string union.
- Content projection uses `Snippet` + `{@render children()}`, not slots.

## Styling

Every component owns its own scoped `<style>` block using the design tokens from
`src/lib/styles/global.css` (see 04) — don't reach for a global utility class or inline `style`
attribute except for genuinely dynamic values (see `style:background={swatchColor}` in
`onboarding/baby/+page.svelte`).

## Icons

Icon components (`src/lib/components/icons/*.svelte`) take `size`/`color`/`strokeWidth` props and
render a single inline `<svg>`. Add new icons the same way rather than importing an icon library.
