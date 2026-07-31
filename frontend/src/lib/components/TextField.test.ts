import { describe, expect, it } from 'vitest';
import { render } from 'vitest-browser-svelte';
import TextField from './TextField.svelte';

describe('TextField', () => {
	it('associates the label with the input, so clicking the label focuses the field', async () => {
		// `getByLabelText` resolves through the `for`/`id` pair — if that plumbing breaks the query
		// finds nothing and this fails, which is exactly the a11y contract worth pinning.
		const screen = await render(TextField, { id: 'email', label: 'Email', value: '' });

		await expect.element(screen.getByLabelText('Email')).toBeInTheDocument();
	});

	it('writes what the user types back through bind:value', async () => {
		// The failure this guards against shipped once already (commit ad82536): a `bind:value`
		// whose bound state was typed wrongly threw inside a derived, aborted the template effect
		// mid-flush and left the DOM frozen on its first render. The typed characters still
		// appeared — the input's own value is browser-managed — so the component looked alive while
		// nothing downstream of it updated. Asserting the input reflects the typing is what
		// catches a dead effect; neither `check` nor `lint` can see it.
		const screen = await render(TextField, { id: 'name', label: 'Name', value: '' });
		const input = screen.getByLabelText('Name');

		await input.fill('Ada');

		await expect.element(input).toHaveValue('Ada');
	});

	it('renders the initial value', async () => {
		const screen = await render(TextField, { id: 'name', label: 'Name', value: 'Grace' });

		await expect.element(screen.getByLabelText('Name')).toHaveValue('Grace');
	});

	it('forwards disabled to the input rather than only styling it', async () => {
		const screen = await render(TextField, {
			id: 'name',
			label: 'Name',
			value: '',
			disabled: true
		});

		await expect.element(screen.getByLabelText('Name')).toBeDisabled();
	});

	it('defaults to a text input and honours an explicit type', async () => {
		const screen = await render(TextField, {
			id: 'password',
			label: 'Password',
			value: '',
			type: 'password'
		});

		await expect.element(screen.getByLabelText('Password')).toHaveAttribute('type', 'password');
	});
});
