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
			// A second, smaller line under the range of a session listed under the day after the one
			// it started on — so its start time doesn't read as this evening's.
			previousDayMarker: 'prev. day',
			// The matching line under a session listed under the day before the one it ended on.
			nextDayMarker: 'into today',
			// A midnight-crossing session leads with its share of this section's day — the part the
			// day's totals count — and keeps its full length alongside.
			partialDuration: (dayShare: string, total: string) => `${dayShare} (${total})`,
			sleepGroup: (duration: string, count: number) => `${duration} · ${count} sleeps`,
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
			changeStart: 'Change start time',
			startInFuture: "The start time can't be in the future.",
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
			breastfeeding: 'Breastfeeding',
			sleep: 'Sleep'
		},
		// The 7/30/90-day toggle shared by the breastfeeding and sleep history tabs.
		range: {
			sevenDays: '7 days',
			thirtyDays: '30 days',
			ninetyDays: '90 days'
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
			empty: {
				title: 'No breastfeeding sessions yet',
				subtitle: 'Completed sessions in this range will show up here as a daily chart.'
			},
			error: 'Could not load the breastfeeding history.'
		},
		sleep: {
			title: 'Sleep',
			chartAriaLabel: 'Sleep per day',
			barDetail: (date: string, duration: string) => `${date}: ${duration}`,
			empty: {
				title: 'No sleep logged yet',
				subtitle: 'Completed sleeps in this range will show up here as a daily chart.'
			},
			error: 'Could not load the sleep history.'
		}
	},
	// Development leaps ("utvecklingssprång") — the fussy, clingy weeks a baby goes through while
	// something new is coming together. This is popular parenting literature, not settled
	// developmental science, so every string below describes a guide and none of them frames a leap
	// as a milestone a baby is failing to reach. Windows and week numbers live in
	// `leap-schedule.ts`; anything a caregiver reads lives here.
	leaps: {
		numbered: (n: number) => `Leap ${n}`,
		status: {
			upcoming: 'Coming up',
			ongoing: 'Happening now',
			past: 'Passed',
			inProgress: 'In progress',
			completed: 'Done'
		},
		// The leap line on the Today block: which leap, and when. One line, under the week note.
		card: {
			startsInDays: (days: number) => (days === 1 ? 'Starts tomorrow' : `Starts in ${days} days`),
			startsToday: 'Starts today',
			startedDaysAgo: (days: number) =>
				days === 0 ? 'Started today' : days === 1 ? 'Started yesterday' : `Started ${days} days ago`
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
			readMore: 'Read more'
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
	// Weekly development notes — what is changing for the baby right now, week after week and then
	// month after month. The ages come from Rikshandboken i barnhälsovård and 1177; the reading
	// between their key ages is this app's own, which is why every entry hedges its timing and none
	// of them claims a dated event. Only the entries sitting on one of Rikshandboken's nyckelåldrar
	// (weeks 4, 7, 26, 44 and month 18) mention BVC — the rest do not borrow authority they lack.
	// Anchors live in `development-notes.ts`; anything a caregiver reads lives here.
	development: {
		title: 'Development',
		navAria: 'Development',
		blockAria: 'What is changing this week',
		weekLabel: (n: number) => `Week ${n}`,
		monthLabel: (n: number) => `Month ${n}`,
		overview: {
			now: 'Now',
			upcoming: 'Coming up',
			past: 'Earlier',
			// The credit is careful about what it credits: the two sources set the key ages, and the
			// weeks in between are ours. Naming them as Swedish child-health sources rather than
			// assuming the English reader knows them.
			sourceNote:
				'The ages here follow Rikshandboken i barnhälsovård and 1177, the Swedish child-health sources.',
			sourceOwnWords: 'The week-by-week reading between those ages is our own.',
			disclaimer: 'Every baby develops at their own pace. This is a guide, not a checklist.',
			allDoneTitle: 'Past the last note',
			allDoneSubtitle: 'The list stays here if you want to look back over it.'
		},
		notes: {
			week0: {
				name: 'The first days',
				body: 'The first days are mostly sleep, warmth and skin. Your baby sees best at about the distance between your face and theirs when you are holding them, and already treats your voice as something familiar. Nothing here needs practising.'
			},
			week1: {
				name: 'Skin and smell',
				body: 'Smell does much of the work this early — your baby knows yours long before they can see you clearly. Sounds startle easily and settle just as quickly when they are held. Being close is the whole of it right now.'
			},
			week2: {
				name: 'Face distance',
				body: 'Faces beat everything else on offer, and the sharpest view is roughly a forearm away. High-contrast patterns hold attention longer than soft ones. You are already doing the useful thing every time you look back.'
			},
			week3: {
				name: 'Eyes that follow',
				body: 'Around now the eyes start following something moving slowly across their view, losing it, and finding it again. It takes real effort, so it comes and goes. Slow is what makes it possible.'
			},
			week4: {
				name: 'Contact and calm',
				body: 'By about a month most babies fix on a face, react to a sudden sound and settle to a familiar voice — the things the four-week visit at BVC looks at. Alert stretches are still short and irregular. What you have noticed at home is worth saying out loud there.'
			},
			week5: {
				name: 'Sounds get answers',
				body: 'Somewhere in here the first vowel sounds arrive — long, open, and aimed at you rather than at nothing in particular. Leaving a gap after one tends to invite another. That gap is where conversation starts.'
			},
			week6: {
				name: 'The gaze holds',
				body: 'Eye contact starts lasting longer than a glance, and it becomes clearer that it is you being looked at. Alert stretches grow with it. Being watched this closely is tiring for both of you.'
			},
			week7: {
				name: 'The first real smile',
				body: 'Somewhere between six and eight weeks comes a smile aimed at you rather than a sleepy reflex — the one BVC asks about at this visit. It comes most easily when you are close and undistracted. It is also the first thing your baby can do to change how you feel.'
			},
			week8: {
				name: 'Talking without words',
				body: 'Sounds, pauses and expressions start arranging themselves into turns. Wait after each noise and another usually comes back. This is language working long before any words are in it.'
			},
			week9: {
				name: 'Colour arrives',
				body: 'Over these weeks the world sorts itself into colours rather than light and dark. Strong, saturated colours land first; pastels take longer. Black-and-white books stop being the only ones worth holding up.'
			},
			week10: {
				name: 'Hands find each other',
				body: 'Somewhere in here the hands find each other in the middle and get inspected like something new. Bringing them together is a step towards bringing them to a toy. It needs no encouraging — it arrives on its own.'
			},
			week11: {
				name: 'Sound gets direction',
				body: 'A sound off to one side starts turning the head rather than only the eyes. It is slow at first, and often aimed at the wrong place. Talking from wherever you happen to be gives it something to work with.'
			},
			week12: {
				name: 'Heads up',
				body: 'On their stomach the head starts coming up and staying up for a moment. 1177 gives this a wide window — anywhere from one to five months — so the range is normal rather than a schedule. Short and often beats long and miserable.'
			},
			week13: {
				name: 'Reaching begins',
				body: 'Batting at things comes well before grabbing them, and mostly misses. Anything hanging within arm’s reach gets a lot of use. The misses are the practice.'
			},
			week14: {
				name: 'All to the mouth',
				body: 'The mouth becomes the main instrument for working out what something is. This is investigation rather than hunger. It is also the point at which what is on the floor starts to matter.'
			},
			week15: {
				name: 'Laughing out loud',
				body: 'Laughter turns into a real sound around now, and it is repeatable — which means it will be repeated. Whatever caused it gets tried again immediately. So do you.'
			},
			week16: {
				name: 'A grip with intent',
				body: 'Grabbing stops being reflex and starts being aimed, though 1177 gives intentional grasping a window from two to six months. Hair, glasses and whatever is on your plate are all fair targets. Nothing loose is safe from here on.'
			},
			week17: {
				name: 'Rolling is coming',
				body: 'Rocking, twisting and kicking onto one side usually arrive before the roll itself. It often happens for the first time when nobody is watching. Changing tables stop being somewhere to step away from.'
			},
			week18: {
				name: 'Faces they know',
				body: 'Familiar faces start getting a different reception from new ones. This is recognition rather than shyness, which comes later. Visitors may need a slower approach than they expect.'
			},
			week19: {
				name: 'Two hands, one thing',
				body: 'Objects start being held in both hands, turned over, and looked at from more than one angle. Turning something around is how it gets understood. Simple things work better than busy ones for this.'
			},
			week20: {
				name: 'Rolling over',
				body: 'Somewhere in the three-to-eight-month window most babies roll one way, and eventually the other. Some manage it once and then lose interest for weeks. Floor space matters more than equipment.'
			},
			week21: {
				name: 'Voices and moods',
				body: 'Your tone starts landing before your words do — a sharp voice registers, a warm one settles. Their own sounds begin carrying mood too. It is worth noticing how much is already being read.'
			},
			week22: {
				name: 'Sitting with support',
				body: 'Propped up, the world looks different, and hands come free while sitting. 1177 puts sitting with support somewhere between four and nine months. Time on the floor is what builds it.'
			},
			week23: {
				name: 'Babble with edges',
				body: 'Consonants arrive and turn cooing into syllables — ba, da, ga, repeated for the sound of it. Repeating them back usually buys another round. It is practice, and it wants an audience.'
			},
			week24: {
				name: 'Watching you eat',
				body: 'Meals get watched closely, and hands reach for whatever is on your plate. Interest comes before readiness, and the two are not the same thing. Watching is how it starts.'
			},
			week25: {
				name: 'Passing it over',
				body: 'Something held in one hand starts making its way to the other, deliberately. It sounds small and is not — it needs both hands working to one plan. Holding two things at once follows soon after.'
			},
			week26: {
				name: 'Half a year',
				body: 'Around six months many babies sit with support, roll somewhere, reach for what they want and pass it from hand to hand, while babble picks up consonants. This is one of the ages BVC looks more closely, so it is worth taking stock of what you have noticed. The spread between babies here is wide and entirely ordinary.'
			},
			week28: {
				name: 'Sitting steadier',
				body: 'Sitting starts holding without hands out for balance, though toppling is still routine. 1177 gives unaided sitting a five-to-ten-month window. Something soft behind them saves a good deal of drama.'
			},
			week30: {
				name: 'Getting somewhere',
				body: 'Shuffling, rolling, commando-crawling — the method matters far less than the intent. 1177 notes that some babies skip crawling altogether and go straight to walking. Whatever moves them counts.'
			},
			week32: {
				name: 'Name recognition',
				body: 'Their own name starts pulling attention out of whatever else is going on. It works best when it is not competing with much. Using it before a request rather than in the middle of one helps.'
			},
			week34: {
				name: 'Pulling to stand',
				body: 'Furniture becomes a tool, and standing up turns out to be easier than sitting back down — which is usually how you find out about it. 1177 puts this anywhere from six to sixteen months. Low, stable things are the ones that get used.'
			},
			week36: {
				name: 'Still there unseen',
				body: 'Something that goes out of sight starts being looked for rather than forgotten. It is also why leaving the room gets harder for a while. Hiding and finding games are the same idea, played for fun.'
			},
			week38: {
				name: 'Pointing at things',
				body: 'Pointing starts being about showing you something rather than getting it. Following the point and naming what is there is the whole of the response. It is one of the first real conversations you share.'
			},
			week40: {
				name: 'Cruising the furniture',
				body: 'Sideways steps along the sofa come well before steps across the room. Bare feet grip better than socks on most floors. Falling is part of the method rather than a failure of it.'
			},
			week42: {
				name: 'Copying you',
				body: 'Wiping, brushing, tapping at a phone — around now whatever you do starts getting copied, sincerely and badly. Being copied is an efficient way to notice your own habits. It also makes ordinary chores briefly interesting.'
			},
			week44: {
				name: 'Thumb and finger',
				body: 'The grip refines somewhere in here — thumb and forefinger instead of the whole hand, which 1177 places between nine and twelve months and which turns every crumb on the floor into a project. Around ten months BVC looks at how your baby moves, plays and makes contact. Small objects deserve a second look now.'
			},
			week46: {
				name: 'First words forming',
				body: 'Sounds start settling into something that means the same thing each time, often long before it sounds like a word. Understanding runs well ahead of speaking. Naming what they are already looking at does more than quizzing them.'
			},
			week48: {
				name: 'Understanding no',
				body: 'A firm no starts registering, though acting on it is a separate skill that arrives later. Fewer nos and more moving things out of reach is usually the easier trade. Consistency matters more than volume.'
			},
			week50: {
				name: 'Standing alone',
				body: 'A few seconds of standing with nothing held onto usually turns up before the first step. It often ends in a surprised sit-down. 1177 puts walking unaided anywhere from eight to eighteen months.'
			},
			month12: {
				name: 'The first birthday',
				body: 'A year in, the range between babies is at its widest — some walk and have a word, others do neither, and both are ordinary. What they share is intent: they want something specific and will let you know. Comparing is the least useful thing available.'
			},
			month13: {
				name: 'First steps',
				body: 'Walking arrives somewhere inside a very wide window, and the first steps are usually a stagger between two people. Hands go up for balance rather than for help. Shoes are for outside; indoors, bare feet do more.'
			},
			month14: {
				name: 'Words with meaning',
				body: 'A handful of words start meaning the same thing every time, even when they only half sound like words. Understanding stays far ahead of speaking. Repeating back what they meant, in full, does the work.'
			},
			month15: {
				name: 'Showing and sharing',
				body: 'Things start being brought to you — a stone, a sock, something unidentifiable. The point is the sharing rather than the object. Receiving it properly is the whole game.'
			},
			month16: {
				name: 'Climbing everything',
				body: 'Anything with a height tends to become a route around now. Judgement lags a long way behind ability at this stage. Rearranging what is climbable is easier than watching constantly.'
			},
			month17: {
				name: 'Pretend begins',
				body: 'An empty cup starts getting drunk from, a phone talked into. Pretending means holding one thing in mind while looking at another, which is new. Joining in beats correcting.'
			},
			month18: {
				name: 'Words and a will',
				body: 'Around eighteen months most children have words that mean the same thing each time and understand a good many more, and BVC looks at language, play and contact at this visit. Play turns pretend, and the will arrives alongside it. Knowing what you want before you can say it is frustrating, and it shows.'
			},
			month19: {
				name: 'Big feelings',
				body: 'Feelings arrive at full size with no way to explain them. Waiting it out nearby tends to work better than reasoning through it. It passes faster with company than with instruction.'
			},
			month20: {
				name: 'Two words together',
				body: 'Two words start arriving as a pair — more milk, daddy shoe. This is grammar starting rather than vocabulary merely growing. Expanding it back into a full sentence is the useful reply.'
			},
			month21: {
				name: 'Doing it themselves',
				body: 'Shoes, spoons, zips — all of it becomes something to attempt alone, badly and slowly. Building in time for the attempt saves the argument. Help offered before it is wanted is usually refused.'
			},
			month22: {
				name: 'Other children',
				body: 'Other children start getting watched closely, and played alongside rather than with. Sharing is genuinely beyond them for a while yet. Two of the same thing prevents most of the trouble.'
			},
			month23: {
				name: 'Sorting and stacking',
				body: 'Things start being put in order — by size, by colour, by some rule of their own. Interrupting a sequence halfway is a real grievance. Letting it finish is usually quicker than the alternative.'
			},
			month24: {
				name: 'Two years old',
				body: 'Two years in, sentences are forming, pretend play has plots, and opinions are firm. From here the changes come slower and less on a schedule, which is where this list stops. What follows is better measured in months than in weeks.'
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
				development: 'Development',
				developmentHint:
					'Hides the weekly note on Today and the development screen. Anything you have marked is kept.',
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
