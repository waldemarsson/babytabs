// Pulls in the module augmentation that adds `expect.element()` and the jest-dom matchers
// (`toBeDisabled`, `toHaveTextContent`, …) to vitest's `expect`. Without it the component project's
// tests type-check as errors even though they run fine, since `svelte-check` sees the whole `src`
// tree and has no other reason to load `@vitest/browser`'s types.
/// <reference types="@vitest/browser/matchers" />
