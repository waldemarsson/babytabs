// The reference dictionary — every other locale must satisfy this shape (see state.svelte.ts).
// Leaves are either a plain string, or a function that builds a string from typed params (no
// runtime template-parsing needed; params are just interpolated via a JS template literal).
export const en = {
	common: {
		loading: 'Loading…',
		back: 'Back',
		cancel: 'Cancel',
		save: 'Save',
		undo: 'Undo',
		backToToday: 'Back to Today',
		justNow: 'just now',
		offlineBanner: "You're offline. Reconnect to start or stop timers."
	},
	duration: {
		minutes: (n: number) => `${n} min`,
		hours: (n: number) => `${n}h`,
		hoursAndMinutes: (h: number, m: number) => `${h}h ${String(m).padStart(2, '0')}m`,
		ago: (duration: string) => `${duration} ago`
	},
	auth: {
		signIn: {
			iconAlt: 'BabyTabs icon',
			title: 'Sign in to BabyTabs',
			subtitle: "We'll email you a magic link — no password needed.",
			emailLabel: 'Email',
			emailPlaceholder: 'you@email.com',
			submit: 'Send magic link'
		},
		checkEmail: {
			title: 'Check your email',
			bodyBefore: 'We sent a magic link to ',
			bodyAfter: '. Tap it on this device to continue.',
			resend: 'Resend link',
			useDifferentEmail: 'Use a different email',
			devNoticePrefix: "Dev mode — link isn't emailed yet:"
		},
		verify: {
			verifying: 'Signing you in…',
			success: 'Signed in! Redirecting…',
			missingToken: 'Missing token.',
			requestNewLink: 'Request a new link'
		}
	},
	onboarding: {
		name: {
			title: 'What should we call you?',
			subtitle: 'This appears next to things you log, so your partner knows who did what.',
			fieldLabel: 'First name',
			submit: 'Continue'
		},
		household: {
			title: 'Set up your household',
			subtitle: 'A household shares one baby timeline between caregivers.',
			createTitle: 'Create a new household',
			createSubtitle: 'Start tracking for your baby',
			joinTitle: 'Join with an invite code',
			joinSubtitle: 'Enter a code from your partner'
		},
		baby: {
			title: 'Add your baby',
			subtitle: 'You can add more babies later.',
			nameLabel: "Baby's name",
			birthDateLabel: 'Birth date',
			birthDateFutureError: "Birth date can't be in the future.",
			avatarColorLabel: 'Avatar color',
			avatarColorNames: {
				sage: 'Sage',
				peach: 'Peach',
				blue: 'Blue',
				lavender: 'Lavender'
			},
			submit: 'Add baby'
		},
		invite: {
			title: 'Invite your partner',
			subtitle: (babyName: string) => `Share this code so they can join ${babyName}'s timeline.`,
			defaultBabyName: 'your baby',
			shareTitle: 'BabyTabs invite code',
			codeLabel: 'Invite code',
			shareCode: 'Share code',
			copyCode: 'Copy code',
			copied: 'Copied!',
			skip: 'Skip for now'
		},
		join: {
			title: 'Join your household',
			subtitle: 'Enter the code your partner shared with you.',
			submit: 'Join household'
		}
	},
	today: {
		greeting: {
			morning: 'Good morning',
			afternoon: 'Good afternoon',
			evening: 'Good evening'
		},
		accountAria: 'Account',
		growthAria: 'Growth',
		hero: {
			awakeTitle: (babyName: string) => `${babyName} is awake`,
			awakeSubtitle: (duration: string) => `Awake for ${duration}`,
			lastSleepLabel: 'Last sleep',
			lastSleepSummary: (duration: string, endedAt: string) => `${duration} nap · ended ${endedAt}`
		},
		stats: {
			lastFeedLabel: 'Last feed',
			lastDiaperLabel: 'Last diaper',
			// The Feed tile's icon names the method (bottle vs breast), so the value text carries only
			// what the icon can't — and stays short enough to fit a third of the row, which
			// "Breast · L10/R8" never did. A finished breastfeed's sides are that remainder; a bottle
			// has nothing to add beyond the word itself.
			bottleSummary: 'Bottle',
			breastSummary: (
				firstLabel: string,
				firstMin: number,
				secondLabel: string,
				secondMin: number
			) => `${firstLabel}${firstMin}/${secondLabel}${secondMin}`
		},
		breast: {
			left: 'Left',
			right: 'Right',
			leftAbbr: 'L',
			rightAbbr: 'R'
		},
		// A running breastfeed, rendered the same way a running sleep is: a hero card at the top of
		// the screen plus the Feed tile turning primary for the duration. The tile's own value is
		// just the live side (`breast.left`/`breast.right`) — the icon already says "breast".
		activeFeed: {
			heroTitle: (babyName: string) => `${babyName} is feeding`,
			// "Left · 5:32" while a side is running; "Left · Paused" when none is.
			heroSubtitle: (sideLabel: string, status: string) => `${sideLabel} · ${status}`,
			paused: 'Paused'
		},
		diaperSummary: {
			heading: 'Diapers today',
			total: (n: number) => `${n} total`,
			pee: (n: number) => `${n} pee`,
			poop: (n: number) => `${n} poop`,
			nothing: (n: number) => `${n} nothing`
		},
		// The Sleep/Feed/Diaper status-tile row: each tile is both a status display and its
		// activity's entry point (see `TodayStatusPanel`), so its label is a bare category word —
		// the tile's value/meta slots (formatted by the route, not here) carry the actual status.
		tiles: {
			sleep: 'Sleep',
			feed: 'Feed',
			diaper: 'Diaper',
			awake: 'Awake',
			asleep: 'Asleep',
			placeholder: 'Not logged yet'
		},
		// The full-width vitamin D strip beneath the tile row.
		vitaminDStrip: {
			label: 'Vitamin D',
			untaken: 'Not given yet',
			taken: (time: string, name: string) => `${time} · ${name}`,
			pending: 'Logging…'
		},
		empty: {
			title: 'Nothing logged yet today',
			subtitle: 'Log something below to get started.'
		},
		refresh: {
			pull: 'Pull to refresh',
			release: 'Release to refresh',
			refreshing: 'Refreshing…'
		},
		timeline: {
			heading: 'Today',
			yesterdayHeading: 'Yesterday',
			confirmDeletePrompt: 'Delete this event?',
			confirmDelete: 'Delete',
			cancelDelete: 'Cancel',
			deleting: 'Deleting…',
			// Time column. A finished durational event shows both ends; one that is still running
			// shows its start and an open-ended dash.
			timeRange: (start: string, end: string) => `${start}–${end}`,
			timeRangeOngoing: (start: string) => `${start} –`,
			// Details column. No event name here — the row's icon names the event, so repeating
			// "Breastfed"/"Bottle"/"Diaper" in text would just cost width.
			breastfeed: (
				duration: string,
				firstLabel: string,
				firstMin: number,
				secondLabel: string,
				secondMin: number
			) => `${duration} · ${firstLabel}${firstMin}/${secondLabel}${secondMin}`,
			bottle: (amountMl: number) => `${amountMl} ml`,
			vitaminD: (drops: number) => `${drops} drops`
		},
		diaperType: {
			pee: 'Pee',
			poop: 'Poop',
			both: 'Both',
			nothing: 'Nothing'
		}
	},
	log: {
		nowContext: (babyName: string) => `${babyName} · now`,
		diaper: {
			title: 'Log diaper',
			editTitle: 'Edit diaper',
			addNote: 'Add note',
			noteLabel: 'Note',
			savedTitle: 'Diaper logged',
			saved: (typeLabel: string) => `${typeLabel} · ${en.common.justNow}`
		},
		feed: {
			title: 'Log feed',
			bottleTitle: 'Bottle',
			bottleSubtitle: 'Log an amount in ml'
		},
		bottle: {
			title: 'Log bottle',
			editTitle: 'Edit bottle',
			customAmount: 'Custom amount',
			customAmountLabel: 'Amount (ml)',
			noteLabel: 'Note',
			savedTitle: 'Bottle logged',
			saved: (amountMl: number) => `${amountMl} ml · ${en.common.justNow}`
		},
		breastfeed: {
			sideTitle: 'Start breastfeeding',
			suggestedStartBefore: 'Suggested start: ',
			startLeft: 'Start Left',
			startRight: 'Start Right',
			activeTitle: 'Breastfeeding',
			total: (duration: string) => `Total ${duration}`,
			currentSideLabel: 'Current side',
			pausedLabel: 'Paused',
			sessionTitle: 'This session',
			switchTo: (sideLabel: string) => `Switch to ${sideLabel}`,
			pause: 'Pause',
			resume: 'Resume',
			finish: 'Finish',
			savedTitle: 'Feed logged'
		},
		sleep: {
			editTitle: 'Edit sleep',
			startTimeLabel: 'Start time',
			endTimeLabel: 'End time',
			activeTitle: (babyName: string) => `${babyName} is sleeping`,
			startedAgo: (duration: string) => `Started ${duration} ago`,
			stop: 'Stop sleep',
			savedTitle: 'Nap logged',
			saved: (duration: string, startClock: string, endClock: string) =>
				`${duration} · ${startClock}–${endClock}`
		}
	},
	growth: {
		title: 'Growth',
		addWeight: '+ Add weight',
		backToGrowth: 'Back to Growth',
		// A space-grouped integer ("4 200 g"), not the browser's default locale grouping — grams
		// throughout, including this label, per the weight-tracking spec's axis rule.
		weightGrams: (grams: number) => `${grams.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ' ')} g`,
		empty: {
			title: 'No weights yet',
			subtitle: "Log your baby's weight to start tracking growth over time."
		},
		add: {
			title: 'Log weight',
			gramsLabel: 'Weight (g)',
			dateLabel: 'Date',
			savedTitle: 'Weight logged',
			saved: (grams: number) => `${en.growth.weightGrams(grams)} · ${en.common.justNow}`
		},
		edit: {
			title: 'Edit weight',
			deleteWeight: 'Delete weight',
			deleteConfirmPrompt: 'Delete this weight? This cannot be undone.'
		}
	},
	settings: {
		home: {
			title: 'Settings',
			account: 'Account',
			household: 'Household',
			householdCount: (n: number) => `${n} members`,
			babies: 'Babies',
			babiesCount: (n: number) => `${n} babies`
		},
		account: {
			title: 'Account',
			nameLabel: 'Name',
			emailLabel: 'Email',
			verified: 'Verified',
			languageLabel: 'Language',
			saveChanges: 'Save changes',
			logOut: 'Log out'
		},
		household: {
			title: 'Household',
			you: '(you)',
			admin: 'Admin',
			joined: (date: string) => `Joined ${date}`,
			remove: 'Remove',
			removeConfirmPrompt: (name: string) => `Remove ${name} from this household?`,
			inviteCodeLabel: 'Invite code',
			shareCode: 'Share code',
			rotateCode: 'Rotate code',
			leaveHousehold: 'Leave household',
			leaveConfirmPrompt: 'Leave this household?',
			leaveSoleMemberHelper: "You're the only member — delete the household instead of leaving.",
			deleteHousehold: 'Delete household',
			deleteHelper: "Only available when you're the sole member",
			deleteConfirmPrompt: 'Delete this household? This removes all babies and cannot be undone.'
		},
		babies: {
			title: 'Babies',
			born: (date: string, age: string) => `Born ${date} · ${age}`,
			addBaby: '+ Add baby',
			ageNewborn: 'Newborn',
			ageDays: (n: number) => `${n}d`,
			ageWeeks: (n: number) => `${n}w`,
			ageMonths: (n: number) => `${n}mo`
		},
		editBaby: {
			title: 'Edit baby',
			saveChanges: 'Save changes',
			removeBaby: 'Remove baby',
			removeConfirmPrompt: 'Remove this baby? This cannot be undone.'
		}
	}
};

export type Dictionary = typeof en;
