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
	// The screens shown when something has already gone wrong. `unreachable` names the VPN on
	// purpose: BabyTabs runs on the household's own network, so "can't reach the server" has
	// exactly one likely cause and one fix, and a generic "check your connection" would be
	// actively misleading — the phone's connection is usually fine.
	errorPage: {
		unreachable: {
			title: "Can't reach BabyTabs",
			body: "BabyTabs runs on your home network. If you're away from home, check that your VPN is connected.",
			retry: 'Try again',
			retrying: 'Checking…'
		},
		generic: {
			title: 'Something went wrong',
			body: 'This screen ran into an error. Trying again usually clears it.',
			retry: 'Try again',
			backToToday: 'Back to Today',
			// Shown when the thrown value carried no message of its own — `hooks.client.ts`
			// deliberately returns an empty string there rather than inventing English copy.
			unknownError: 'No further detail',
			detail: (status: number, message: string) => `${status} · ${message}`
		}
	},
	duration: {
		minutes: (n: number) => `${n} min`,
		hours: (n: number) => `${n}h`,
		hoursAndMinutes: (h: number, m: number) => `${h}h ${String(m).padStart(2, '0')}m`,
		ago: (duration: string) => `${duration} ago`
	},
	// Elapsed age, in the units a caregiver uses at each stage — see `formatBabyAge` for which pair
	// applies when. Top-level rather than under `settings.babies` because both the Today header and
	// the Babies list render it.
	age: {
		newborn: 'Newborn',
		days: (n: number) => `${n}d`,
		weeks: (n: number) => `${n}w`,
		months: (n: number) => `${n}mo`,
		years: (n: number) => `${n}y`,
		weeksAndDays: (w: number, d: number) => `${w}w ${d}d`,
		monthsAndWeeks: (mo: number, w: number) => `${mo}mo ${w}w`,
		yearsAndMonths: (y: number, mo: number) => `${y}y ${mo}mo`
	},
	auth: {
		signIn: {
			iconAlt: 'BabyTabs icon',
			title: 'Sign in to BabyTabs',
			subtitle: "We'll email you a code — no password needed.",
			emailLabel: 'Email',
			emailPlaceholder: 'you@email.com',
			submit: 'Send code'
		},
		checkEmail: {
			title: 'Check your email',
			bodyBefore: 'We sent a 6-digit code to ',
			bodyAfter: '. Enter it below to sign in.',
			codeLabel: 'Code',
			codePlaceholder: '000000',
			submit: 'Sign in',
			resend: 'Send a new code',
			resent: 'New code sent. The previous one no longer works.',
			useDifferentEmail: 'Use a different email'
		},
		errors: {
			// Deliberately one message for every verification failure — wrong, expired, replayed,
			// or too many attempts. The API refuses to distinguish them and so does the UI.
			invalidCode: 'That code is invalid or has expired. Request a new one if it has been a while.',
			sendFailed: "We couldn't send the code right now. Try again in a moment.",
			tooManyAttempts: 'Too many attempts. Wait a minute, then try again.',
			// Covers both limits on requesting: too fast from this device, and too many codes sent
			// to this address. The client can't tell which fired, and the user's move is the same.
			tooManyRequests: 'Too many code requests. Wait a few minutes, then try again.'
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
			// Optional, and collected only for the development-leap timeline, which is measured from
			// the due date rather than the birth date.
			dueDateLabel: 'Due date (optional)',
			dueDateAdd: '+ Add a due date',
			dueDateRemove: 'Remove due date',
			dueDateHint:
				'Only needed if your baby arrived early or late. Used to time development leaps.',
			dueDateRangeError: 'Due date must be within 60 days of the birth date.',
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
		chartsAria: 'Charts',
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
		// The day-total card beneath the tile row: three columns in the same Sleep/Feed/Diapers order
		// as the tiles above, so the two read as one system. Column labels are spelled out here
		// rather than reused from `tiles` — these head a plural tally ("Diapers"), not a single
		// entry point ("Diaper"), and the two sets are free to diverge per locale.
		dailySummary: {
			sleep: 'Sleep',
			feed: 'Feed',
			diapers: 'Diapers',
			/** A column with nothing logged today. */
			none: '—',
			naps: (n: number) => (n === 1 ? '1 nap' : `${n} naps`),
			feeds: (n: number) => (n === 1 ? '1 feed' : `${n} feeds`),
			// Breast minutes and bottle ml are different units, so the feed row prints both rather
			// than one combined number; either is dropped when it's zero, and breast minutes lead
			// when the day had both.
			milliliters: (n: number) => `${n} ml`,
			feedTotal: (breastMinutes: string, bottleMl: string) => `${breastMinutes} · ${bottleMl}`,
			// Empty diapers get their own key rather than a third fragment appended by the formatter:
			// most days have none, and `0 empty` isn't worth the width.
			diaperBreakdown: (pee: number, poop: number) => `${pee} pee · ${poop} poop`,
			diaperBreakdownWithEmpty: (pee: number, poop: number, empty: number) =>
				`${pee} pee · ${poop} poop · ${empty} empty`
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
			// A tile's value slot is ~101px at 320px of screen content, and "Not logged yet" needs
			// 125 of them at 14.5px bold. The label directly above already names the category, so
			// the shorter form loses nothing a caregiver needed.
			placeholder: 'Not yet'
		},
		// The vitamin D cell — a peer in the tile grid, not the full-width strip it used to be.
		// Taken needs no joined string: the clock time goes in the tile's meta slot and the
		// caregiver's name in its value slot, the same two slots every other tile uses.
		vitaminDTile: {
			label: 'Vitamin D',
			// Same slot limit as `tiles.placeholder` — "Not given yet" needs 114px of the 101 a tile
			// has. The label above it supplies the "vitamin D" half of the sentence.
			untaken: 'Not given',
			pending: 'Logging…',
			// The warning skin's non-colour cue (`StatusTile`'s `warning` prop) — visually hidden, so
			// its length isn't constrained by the tile's slots the way the two strings below are. It
			// joins the label and value already in the tile's accessible name, so it reads as an
			// addition rather than a restatement of "Vitamin D, Not given".
			lateWarning: 'Still not given this afternoon.',
			// The meta row is 11px and ellipsizes (see StatusTile.svelte) — kept to roughly this
			// length so it never clips.
			missedYesterdayNote: 'Missed yesterday'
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
			empty: 'Empty',
			sized: (size: string, type: string) => `${size} ${type}`
		},
		diaperSize: {
			small: 'Small',
			large: 'Large'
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
			savedTitle: 'Feed logged',
			// The segment editor. A breastfeed is corrected by editing its segments, not by moving a
			// session start/end: the totals and the left/right split are derived from the segments,
			// so those are the only numbers there are to fix.
			editTitle: 'Edit breastfeed',
			segmentsLabel: 'Segments',
			segmentStartLabel: 'Start',
			segmentEndLabel: 'End',
			addSegment: 'Add segment',
			removeSegment: 'Remove segment',
			noteLabel: 'Note',
			// The live preview above Save. Pause gaps sit inside the window but outside the total,
			// so both numbers are shown rather than leaving the difference to be inferred.
			summary: (window: string, total: string, leftMin: number, rightMin: number) =>
				`${window} · ${total} · ${en.today.breast.leftAbbr}${leftMin}/${en.today.breast.rightAbbr}${rightMin}`,
			errors: {
				empty: 'A session needs at least one segment. Delete the event instead.',
				// Takes the ceiling as a param rather than importing it: this dictionary is imported by
				// `i18n/state.svelte`, so importing a lib module here closes a cycle back onto itself
				// (`locales/en` → … → `format` → `i18n/state.svelte` → `locales/en`) and puts `en` in
				// its temporal dead zone if the dictionary is ever the module entered first.
				overMax: (max: number) => `A session can have at most ${max} segments.`,
				incomplete: (position: number) => `Segment ${position} needs both a start and an end.`,
				endsBeforeStart: (position: number) => `Segment ${position} ends before it starts.`,
				overlapping: (position: number) =>
					`Segment ${position} starts before the previous one ends.`
			}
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
	charts: {
		title: 'Charts',
		tabs: {
			label: 'Chart type',
			weight: 'Weight',
			breastfeeding: 'Breastfeeding'
		},
		addWeight: '+ Add weight',
		backToCharts: 'Back to Charts',
		weightGrams: (grams: number) => `${grams.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ' ')} g`,
		// Change since the previous measurement, shown on every weight row but the oldest. The sign
		// is part of the string (typographic minus, not a hyphen) — an unchanged reading gets `±` so
		// the row still reads as "compared", not as a gain of nothing.
		weightDelta: (grams: number) =>
			`${grams > 0 ? '+' : grams < 0 ? '−' : '±'}${en.charts.weightGrams(Math.abs(grams))}`,
		// The weight chart's `role="img"` accessible name. Sits at this level rather than beside
		// `breastfeeding.chartAriaLabel` because the weight chart has no screen object of its own —
		// `charts.add` and `charts.edit` are its two forms, and neither owns the chart itself.
		weightChartAriaLabel: 'Weight over time',
		empty: {
			title: 'No weights yet',
			subtitle: "Log your baby's weight to start tracking growth over time."
		},
		add: {
			title: 'Log weight',
			gramsLabel: 'Weight (g)',
			dateLabel: 'Date',
			savedTitle: 'Weight logged',
			saved: (grams: number) => `${en.charts.weightGrams(grams)} · ${en.common.justNow}`
		},
		edit: {
			title: 'Edit weight',
			deleteWeight: 'Delete weight',
			deleteConfirmPrompt: 'Delete this weight? This cannot be undone.'
		},
		breastfeeding: {
			title: 'Breastfeeding',
			chartAriaLabel: 'Breastfeeding minutes per day',
			barDetail: (date: string, duration: string) => `${date}: ${duration}`,
			range: {
				sevenDays: '7 days',
				thirtyDays: '30 days',
				ninetyDays: '90 days'
			},
			empty: {
				title: 'No breastfeeding sessions yet',
				subtitle: 'Completed sessions in this range will show up here as a daily chart.'
			},
			error: 'Could not load the breastfeeding history.'
		}
	},
	// Development leaps ("utvecklingssprång") — the fussy, clingy weeks a baby goes through while
	// something new is coming together. This is popular parenting literature, not settled
	// developmental science, so every string below describes a guide and none of them frames a leap
	// as a milestone a baby is failing to reach. Windows and week numbers live in
	// `leap-schedule.ts`; anything a caregiver reads lives here.
	leaps: {
		title: 'Development leaps',
		navAria: 'Development leaps',
		// Sits under the overview title. The one place the framework itself is characterised, so a
		// caregiver knows how much weight to give a date on this screen.
		disclaimer: 'A rough guide, not a schedule. Every baby runs to their own clock.',
		numbered: (n: number) => `Leap ${n}`,
		status: {
			upcoming: 'Coming up',
			ongoing: 'Happening now',
			past: 'Passed',
			inProgress: 'In progress',
			completed: 'Done'
		},
		// The Today card. Three lines at most: which leap, when, and what it is about.
		card: {
			startsInDays: (days: number) => (days === 1 ? 'Starts tomorrow' : `Starts in ${days} days`),
			startsToday: 'Starts today',
			startedDaysAgo: (days: number) =>
				days === 0
					? 'Started today'
					: days === 1
						? 'Started yesterday'
						: `Started ${days} days ago`,
			openEnded: 'No fixed end — mark it done when it passes'
		},
		actions: {
			markInProgress: 'Mark as started',
			markCompleted: 'Mark as done',
			clearMark: 'Clear',
			saveError: 'Could not save. Please try again.'
		},
		overview: {
			// Shown when the timeline is running off the birth date because no due date was given.
			// Leaps are counted from the due date, so this is knowingly approximate for a baby born
			// early — the note offers the fix rather than presenting a confident wrong date.
			birthDateFallback: 'Dates are based on the birth date. Add a due date for a closer fit.',
			addDueDate: 'Add a due date',
			dateRange: (start: string, end: string) => `${start} – ${end}`,
			openEndedRange: (start: string) => `From ${start}`,
			markedBy: (name: string) => `Marked by ${name}`,
			readMore: 'Read more',
			// Credit sits once at the foot of the screen rather than per leap: the source covers all
			// ten on a single page, so ten identical links would be noise. The descriptions above are
			// this app's own words — the link is where to find the fuller account.
			sourceNote: 'Leap timings on this screen follow babyhjälp.se’s guide to utvecklingssprång.',
			sourceLink: 'Read more at babyhjalp.se',
			allPassedTitle: 'All ten leaps are behind you',
			allPassedSubtitle: 'The list stays here if you want to look back over it.'
		},
		// One entry per leap: a short name and a sentence about what the baby is working on. Written
		// for this app rather than copied from any source — the week numbers are facts about a
		// published framework, the prose is ours.
		catalogue: {
			leap1: {
				name: 'Sensations',
				description:
					'Sights, sounds and touch start arriving more sharply. Expect a baby who is more alert, and more easily overwhelmed by it.',
				detail:
					'Around now the world stops being a blur. Light, sound and touch arrive with more definition, and a baby who was mostly sleeping starts genuinely looking at things. The flip side is that there is no filter yet — the same sharpness that makes a face interesting makes a busy room exhausting. Quiet rooms, dimmer light and skin contact usually do more than entertainment.'
			},
			leap2: {
				name: 'Patterns',
				description:
					'Repeating shapes and sounds begin to make sense. Hands become fascinating, and the first deliberate grabs appear.',
				detail:
					'Repetition starts to register. Your baby notices that a shape stays the same shape, that a sound comes back, and — the big one — that the hands moving at the edge of their vision belong to them. Expect long stretches of staring at their own fingers, the first swipes at things within reach, and a wider range of noises than the newborn repertoire.'
			},
			leap3: {
				name: 'Nuances',
				description:
					'Small differences in what they see and hear come into focus, and their own voice becomes something to experiment with.',
				detail:
					'Fine distinctions arrive: between two similar sounds, two similar faces, two shades of one colour. Their own voice becomes a toy, so expect experiments with pitch and volume. Movements smooth out too — reaching stops being a lunge and becomes a reach, and things go straight to the mouth, because that is where the best information is. A short leap, often over inside a week.'
			},
			leap4: {
				name: 'Events',
				description:
					'One thing leading to another starts to click. Reaching, grasping and mouthing get noticeably more deliberate.',
				detail:
					'This is where cause and effect lands. Drop the spoon, the spoon falls, someone picks it up — and it can be done again. Vision reaches roughly adult range, so the far side of the room becomes interesting. Grip turns deliberate rather than reflexive. One of the longer leaps, and often one of the harder ones for sleep.'
			},
			leap5: {
				name: 'Relationships',
				description:
					'Distance becomes real — in, out, near, far. Often the leap where separation suddenly matters a great deal.',
				detail:
					'Distance becomes real. Your baby starts to grasp in, out, near and far — and therefore that you can be somewhere they are not. That understanding is usually what separation anxiety is made of, and it arrives alongside more mobility, just as they get the means to follow you. Going and coming back, visibly and often, tends to help more than slipping out unseen.'
			},
			leap6: {
				name: 'Categories',
				description:
					'Things start to sort into kinds. Taking apart becomes a favourite occupation, and hands get much more precise.',
				detail:
					'Things start sorting into kinds: dogs are one thing, cars another, and a new dog is recognisably a dog. Taking apart is the research method of choice. Fine motor control improves noticeably — pincer grip, dropping things on purpose, putting one object inside another. Expect strong opinions about food, and a lot of testing what belongs where.'
			},
			leap7: {
				name: 'Sequences',
				description:
					'Order begins to matter: putting together rather than pulling apart, and a firm opinion about how it should go.',
				detail:
					'Order starts to matter. Where the last leap was about taking apart, this one is about putting together — stacking, posting, fitting — and doing it in the right sequence. That same sense of correct order shows up as willfulness: their way is now a thing they have, and being interrupted mid-sequence is a genuine grievance. Letting them finish, where you can, saves a lot of tears.'
			},
			leap8: {
				name: 'Programs',
				description:
					'Whole routines are understood as routines. "I can do it myself" arrives, along with the moods that come with it.',
				detail:
					'A routine gets understood as a routine — not just “we do these things” but “this is how getting dressed goes”, with steps that can be varied. “I can do it myself” arrives in force, along with the moods of wanting to do something they cannot quite manage yet. Building in extra time is usually cheaper than the argument.'
			},
			leap9: {
				name: 'Principles',
				description:
					'Rules can be thought about, and therefore tested. Expect negotiation, role-play, and deliberate boundary-checking.',
				detail:
					'Rules become things that can be thought about, and therefore tested — repeatedly, and with close attention on your reaction. Role-play starts, negotiation starts, and so does deliberate boundary-checking that can look like defiance but is closer to research. The source gives this leap no clear end; mark it done when it feels done.'
			},
			leap10: {
				name: 'Systems',
				description:
					'They begin to see themselves inside a family and to apply their own rules selectively. A sense of time starts forming.',
				detail:
					'Your child begins to see themselves as part of something — a family, a household with its own way of doing things — and to apply their own principles selectively depending on where they are. A sense of time develops: before, after, later, tomorrow. Like the previous leap, this one has no stated end.'
			}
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
			deleteConfirmPrompt: 'Delete this household? This removes all babies and cannot be undone.',
			tracking: {
				heading: 'What we track',
				subtitle: 'Turn off what you don’t log. Anything already logged stays in the timeline.',
				sleep: 'Sleep',
				feed: 'Feeds',
				diaper: 'Diapers',
				vitaminD: 'Vitamin D',
				leaps: 'Development leaps',
				leapsHint: 'Hides the leap card and screen. Anything you have marked is kept.',
				nothingTracked: 'Nothing is tracked — your home screen will just show the timeline.',
				warningHeading: 'Vitamin D reminder',
				warningEnabled: 'Warn if the dose is late',
				warningDisabledHint: 'Turn vitamin D tracking on to use the reminder.',
				warningHourLabel: 'Warn from',
				warningHourOption: (hour: number) => `${String(hour).padStart(2, '0')}:00`,
				saveError: 'Could not save. Please try again.'
			}
		},
		babies: {
			title: 'Babies',
			born: (date: string, age: string) => `Born ${date} · ${age}`,
			addBaby: '+ Add baby'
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
