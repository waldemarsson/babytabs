import { describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { userEvent } from 'vitest/browser';
import Toggle from './Toggle.svelte';

describe('Toggle', () => {
	it('exposes itself as a switch carrying its label as the accessible name', async () => {
		// `role="switch"`, not a checkbox: assistive tech should announce on/off, and the label is
		// the button's own text rather than a separate element needing association.
		const screen = await render(Toggle, { checked: false, label: 'Sleep', onchange: vi.fn() });

		await expect.element(screen.getByRole('switch', { name: 'Sleep' })).toBeInTheDocument();
	});

	it.each([
		[true, 'true'],
		[false, 'false']
	])('reflects checked=%s as aria-checked=%s', async (checked, expected) => {
		const screen = await render(Toggle, { checked, label: 'Sleep', onchange: vi.fn() });

		await expect.element(screen.getByRole('switch')).toHaveAttribute('aria-checked', expected);
	});

	it.each([[true], [false]])(
		'skins the track as on=%s, which is what actually moves the thumb',
		async (checked) => {
			// `aria-checked` above covers what assistive tech announces; this covers what a sighted
			// user sees, which is carried entirely by the class on the track.
			await render(Toggle, { checked, label: 'Sleep', onchange: vi.fn() });

			const track = document.querySelector('.toggle-track');
			expect(track?.classList.contains('on')).toBe(checked);
		}
	);

	it('reports the value it is moving to, not the one it had', async () => {
		// The caller saves whatever arrives here, so an off-by-one negation would silently persist
		// the opposite of what the caregiver tapped.
		const onchange = vi.fn();
		const screen = await render(Toggle, { checked: false, label: 'Sleep', onchange });

		await screen.getByRole('switch').click();

		expect(onchange).toHaveBeenCalledExactlyOnceWith(true);
	});

	it('reports false when switching off', async () => {
		const onchange = vi.fn();
		const screen = await render(Toggle, { checked: true, label: 'Sleep', onchange });

		await screen.getByRole('switch').click();

		expect(onchange).toHaveBeenCalledExactlyOnceWith(false);
	});

	it('activates from the keyboard', async () => {
		const onchange = vi.fn();
		const screen = await render(Toggle, { checked: false, label: 'Sleep', onchange });

		await screen.getByRole('switch').element().focus();
		await userEvent.keyboard('{Enter}');

		expect(onchange).toHaveBeenCalledExactlyOnceWith(true);
	});

	it('renders an optional hint under the label', async () => {
		const screen = await render(Toggle, {
			checked: true,
			label: 'Warn me',
			hint: 'Needs vitamin D tracking on',
			onchange: vi.fn()
		});

		await expect
			.element(screen.getByRole('switch'))
			.toHaveTextContent('Needs vitamin D tracking on');
	});

	describe('disabled', () => {
		it('is disabled to assistive tech and to the pointer', async () => {
			const onchange = vi.fn();
			const screen = await render(Toggle, {
				checked: true,
				label: 'Warn me',
				disabled: true,
				onchange
			});

			await expect.element(screen.getByRole('switch')).toBeDisabled();
		});

		it('does not report a change when clicked', async () => {
			const onchange = vi.fn();
			const screen = await render(Toggle, {
				checked: true,
				label: 'Warn me',
				disabled: true,
				onchange
			});

			await screen.getByRole('switch').click({ force: true });

			expect(onchange).not.toHaveBeenCalled();
		});
	});
});
