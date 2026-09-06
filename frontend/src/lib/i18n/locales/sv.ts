// The Swedish dictionary. Structurally identical to `en` by construction (`satisfies Dictionary`
// in state.svelte.ts, plus the explicit annotation below) — the compiler is what proves it
// complete, so a key added to `en.ts` and forgotten here fails `npm run check` rather than
// silently rendering `undefined`.
//
// Deliberately imports nothing from `#lib` (see the frontend i18n instructions): `state.svelte.ts`
// reads this module at module scope, so any such import closes a cycle back onto the dictionary.
// Self-references (`sv.common.justNow`) mirror how `en.ts` reuses its own leaves.
//
// Two places where Swedish grammar forced a different shape than the English original, rather than
// a word-for-word swap:
//   - `today.diaperType.sized` joins with `·` and a lowercased size instead of "Small Pee".
//     Swedish adjectives agree with gender ("liten kiss" but "litet bajs"), which a
//     `${size} ${type}` template cannot express from two independent keys.
//   - `log.breastfeed.switchTo` lowercases the side label, since "Byt till Vänster" reads as a
//     proper noun where English "Switch to Left" does not.
import type { Dictionary } from './en';

export const sv: Dictionary = {
	common: {
		loading: 'Laddar…',
		back: 'Tillbaka',
		cancel: 'Avbryt',
		save: 'Spara',
		undo: 'Ångra',
		backToToday: 'Tillbaka till Idag',
		justNow: 'nyss',
		offlineBanner: 'Du är offline. Återanslut för att starta eller stoppa timers.'
	},
	errorPage: {
		unreachable: {
			title: 'Når inte BabyTabs',
			body: 'BabyTabs körs på ditt hemnätverk. Om du är borta hemifrån, kontrollera att din VPN är ansluten.',
			retry: 'Försök igen',
			retrying: 'Kontrollerar…'
		},
		generic: {
			title: 'Något gick fel',
			body: 'Den här skärmen råkade ut för ett fel. Att försöka igen brukar lösa det.',
			retry: 'Försök igen',
			backToToday: 'Tillbaka till Idag',
			unknownError: 'Ingen mer information',
			detail: (status: number, message: string) => `${status} · ${message}`
		}
	},
	duration: {
		minutes: (n: number) => `${n} min`,
		hours: (n: number) => `${n} h`,
		hoursAndMinutes: (h: number, m: number) => `${h} h ${String(m).padStart(2, '0')} min`,
		ago: (duration: string) => `${duration} sedan`
	},
	age: {
		newborn: 'Nyfödd',
		days: (n: number) => `${n} d`,
		weeks: (n: number) => `${n} v`,
		months: (n: number) => `${n} mån`,
		years: (n: number) => `${n} år`,
		weeksAndDays: (w: number, d: number) => `${w} v ${d} d`,
		monthsAndWeeks: (mo: number, w: number) => `${mo} mån ${w} v`,
		yearsAndMonths: (y: number, mo: number) => `${y} år ${mo} mån`
	},
	auth: {
		signIn: {
			iconAlt: 'BabyTabs-ikon',
			title: 'Logga in på BabyTabs',
			subtitle: 'Vi mejlar dig en kod – inget lösenord behövs.',
			emailLabel: 'E-post',
			emailPlaceholder: 'du@epost.se',
			submit: 'Skicka kod'
		},
		checkEmail: {
			title: 'Kolla din e-post',
			bodyBefore: 'Vi skickade en sexsiffrig kod till ',
			bodyAfter: '. Ange den nedan för att logga in.',
			codeLabel: 'Kod',
			codePlaceholder: '000000',
			submit: 'Logga in',
			resend: 'Skicka en ny kod',
			resent: 'Ny kod skickad. Den föregående fungerar inte längre.',
			useDifferentEmail: 'Använd en annan e-postadress'
		},
		errors: {
			invalidCode: 'Koden är ogiltig eller har gått ut. Begär en ny om det var ett tag sedan.',
			sendFailed: 'Vi kunde inte skicka koden just nu. Försök igen om en stund.',
			tooManyAttempts: 'För många försök. Vänta en minut och försök sedan igen.',
			tooManyRequests: 'För många kodförfrågningar. Vänta några minuter och försök sedan igen.'
		}
	},
	onboarding: {
		name: {
			title: 'Vad ska vi kalla dig?',
			subtitle: 'Det här visas bredvid det du loggar, så att din partner ser vem som gjort vad.',
			fieldLabel: 'Förnamn',
			submit: 'Fortsätt'
		},
		household: {
			title: 'Skapa ert hushåll',
			subtitle: 'Ett hushåll delar en gemensam tidslinje för barnet mellan vårdnadshavare.',
			createTitle: 'Skapa ett nytt hushåll',
			createSubtitle: 'Börja spåra för ditt barn',
			joinTitle: 'Gå med via inbjudningskod',
			joinSubtitle: 'Ange en kod från din partner'
		},
		baby: {
			title: 'Lägg till ditt barn',
			subtitle: 'Du kan lägga till fler barn senare.',
			nameLabel: 'Barnets namn',
			birthDateLabel: 'Födelsedatum',
			birthDateFutureError: 'Födelsedatumet kan inte vara i framtiden.',
			dueDateLabel: 'Beräknat födelsedatum (valfritt)',
			dueDateAdd: '+ Lägg till beräknat födelsedatum',
			dueDateRemove: 'Ta bort beräknat födelsedatum',
			dueDateHint:
				'Behövs bara om barnet kom tidigt eller sent. Används för att tajma utvecklingssprången.',
			dueDateRangeError: 'Beräknat födelsedatum måste ligga inom 60 dagar från födelsedatumet.',
			avatarColorLabel: 'Avatarfärg',
			avatarColorNames: {
				sage: 'Salvia',
				peach: 'Persika',
				blue: 'Blå',
				lavender: 'Lavendel'
			},
			submit: 'Lägg till barn'
		},
		invite: {
			title: 'Bjud in din partner',
			subtitle: (babyName: string) =>
				`Dela den här koden så att de kan gå med i ${babyName}s tidslinje.`,
			defaultBabyName: 'ditt barn',
			shareTitle: 'Inbjudningskod till BabyTabs',
			codeLabel: 'Inbjudningskod',
			shareCode: 'Dela kod',
			copyCode: 'Kopiera kod',
			copied: 'Kopierad!',
			skip: 'Hoppa över'
		},
		join: {
			title: 'Gå med i ditt hushåll',
			subtitle: 'Ange koden som din partner delade med dig.',
			submit: 'Gå med i hushåll'
		}
	},
	today: {
		greeting: {
			morning: 'God morgon',
			afternoon: 'God eftermiddag',
			evening: 'God kväll'
		},
		accountAria: 'Konto',
		chartsAria: 'Diagram',
		hero: {
			awakeTitle: (babyName: string) => `${babyName} är vaken`,
			awakeSubtitle: (duration: string) => `Vaken i ${duration}`,
			lastSleepLabel: 'Senaste sömn',
			lastSleepSummary: (duration: string, endedAt: string) =>
				`${duration} tupplur · slutade ${endedAt}`
		},
		stats: {
			lastFeedLabel: 'Senaste matning',
			lastDiaperLabel: 'Senaste blöja',
			bottleSummary: 'Flaska',
			breastSummary: (
				firstLabel: string,
				firstMin: number,
				secondLabel: string,
				secondMin: number
			) => `${firstLabel}${firstMin}/${secondLabel}${secondMin}`
		},
		breast: {
			left: 'Vänster',
			right: 'Höger',
			leftAbbr: 'V',
			rightAbbr: 'H'
		},
		activeFeed: {
			heroTitle: (babyName: string) => `${babyName} äter`,
			heroSubtitle: (sideLabel: string, status: string) => `${sideLabel} · ${status}`,
			paused: 'Pausad'
		},
		dailySummary: {
			sleep: 'Sömn',
			feed: 'Mat',
			diapers: 'Blöjor',
			none: '—',
			naps: (n: number) => (n === 1 ? '1 tupplur' : `${n} tupplurar`),
			feeds: (n: number) => (n === 1 ? '1 matning' : `${n} matningar`),
			milliliters: (n: number) => `${n} ml`,
			feedTotal: (breastMinutes: string, bottleMl: string) => `${breastMinutes} · ${bottleMl}`,
			diaperBreakdown: (pee: number, poop: number) => `${pee} kiss · ${poop} bajs`,
			diaperBreakdownWithEmpty: (pee: number, poop: number, empty: number) =>
				`${pee} kiss · ${poop} bajs · ${empty} torra`
		},
		tiles: {
			sleep: 'Sömn',
			feed: 'Mat',
			diaper: 'Blöja',
			awake: 'Vaken',
			asleep: 'Sover',
			placeholder: 'Inte än'
		},
		vitaminDTile: {
			label: 'D-vitamin',
			untaken: 'Ej given',
			pending: 'Loggar…',
			lateWarning: 'Fortfarande inte given i eftermiddag.',
			missedYesterdayNote: 'Missad igår'
		},
		empty: {
			title: 'Inget loggat idag än',
			subtitle: 'Logga något nedan för att komma igång.'
		},
		refresh: {
			pull: 'Dra för att uppdatera',
			release: 'Släpp för att uppdatera',
			refreshing: 'Uppdaterar…'
		},
		timeline: {
			heading: 'Idag',
			yesterdayHeading: 'Igår',
			confirmDeletePrompt: 'Radera den här händelsen?',
			confirmDelete: 'Radera',
			cancelDelete: 'Avbryt',
			deleting: 'Raderar…',
			timeRange: (start: string, end: string) => `${start}–${end}`,
			timeRangeOngoing: (start: string) => `${start} –`,
			breastfeed: (
				duration: string,
				firstLabel: string,
				firstMin: number,
				secondLabel: string,
				secondMin: number
			) => `${duration} · ${firstLabel}${firstMin}/${secondLabel}${secondMin}`,
			bottle: (amountMl: number) => `${amountMl} ml`,
			vitaminD: (drops: number) => `${drops} droppar`
		},
		diaperType: {
			pee: 'Kiss',
			poop: 'Bajs',
			both: 'Båda',
			empty: 'Torr',
			sized: (size: string, type: string) => `${type} · ${size.toLowerCase()}`
		},
		diaperSize: {
			small: 'Liten',
			large: 'Stor'
		}
	},
	log: {
		nowContext: (babyName: string) => `${babyName} · nu`,
		diaper: {
			title: 'Logga blöja',
			editTitle: 'Redigera blöja',
			addNote: 'Lägg till anteckning',
			noteLabel: 'Anteckning',
			savedTitle: 'Blöja loggad',
			saved: (typeLabel: string) => `${typeLabel} · ${sv.common.justNow}`
		},
		feed: {
			title: 'Logga matning',
			bottleTitle: 'Flaska',
			bottleSubtitle: 'Logga en mängd i ml'
		},
		bottle: {
			title: 'Logga flaska',
			editTitle: 'Redigera flaska',
			customAmount: 'Egen mängd',
			customAmountLabel: 'Mängd (ml)',
			noteLabel: 'Anteckning',
			savedTitle: 'Flaska loggad',
			saved: (amountMl: number) => `${amountMl} ml · ${sv.common.justNow}`
		},
		breastfeed: {
			sideTitle: 'Starta amning',
			suggestedStartBefore: 'Föreslagen start: ',
			startLeft: 'Starta vänster',
			startRight: 'Starta höger',
			activeTitle: 'Ammar',
			total: (duration: string) => `Totalt ${duration}`,
			currentSideLabel: 'Nuvarande sida',
			pausedLabel: 'Pausad',
			sessionTitle: 'Den här omgången',
			switchTo: (sideLabel: string) => `Byt till ${sideLabel.toLowerCase()}`,
			pause: 'Pausa',
			resume: 'Återuppta',
			finish: 'Avsluta',
			savedTitle: 'Matning loggad',
			editTitle: 'Redigera amning',
			segmentsLabel: 'Segment',
			segmentStartLabel: 'Start',
			segmentEndLabel: 'Slut',
			addSegment: 'Lägg till segment',
			removeSegment: 'Ta bort segment',
			noteLabel: 'Anteckning',
			summary: (window: string, total: string, leftMin: number, rightMin: number) =>
				`${window} · ${total} · ${sv.today.breast.leftAbbr}${leftMin}/${sv.today.breast.rightAbbr}${rightMin}`,
			errors: {
				empty: 'En omgång behöver minst ett segment. Radera händelsen istället.',
				overMax: (max: number) => `En omgång kan ha högst ${max} segment.`,
				incomplete: (position: number) => `Segment ${position} behöver både en start och ett slut.`,
				endsBeforeStart: (position: number) => `Segment ${position} slutar innan det börjar.`,
				overlapping: (position: number) => `Segment ${position} börjar innan det föregående slutar.`
			}
		},
		sleep: {
			editTitle: 'Redigera sömn',
			startTimeLabel: 'Starttid',
			endTimeLabel: 'Sluttid',
			activeTitle: (babyName: string) => `${babyName} sover`,
			startedAgo: (duration: string) => `Startade för ${duration} sedan`,
			stop: 'Stoppa sömn',
			savedTitle: 'Tupplur loggad',
			saved: (duration: string, startClock: string, endClock: string) =>
				`${duration} · ${startClock}–${endClock}`
		}
	},
	charts: {
		title: 'Diagram',
		tabs: {
			label: 'Diagramtyp',
			weight: 'Vikt',
			breastfeeding: 'Amning'
		},
		addWeight: '+ Lägg till vikt',
		backToCharts: 'Tillbaka till Diagram',
		weightGrams: (grams: number) => `${grams.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ' ')} g`,
		// Sign and grouping carry the meaning here, not words — same shape as `en`, and the
		// typographic minus and `±` are not locale-specific.
		weightDelta: (grams: number) =>
			`${grams > 0 ? '+' : grams < 0 ? '−' : '±'}${sv.charts.weightGrams(Math.abs(grams))}`,
		weightChartAriaLabel: 'Vikt över tid',
		empty: {
			title: 'Inga vikter än',
			subtitle: 'Logga ditt barns vikt för att börja följa tillväxten över tid.'
		},
		add: {
			title: 'Logga vikt',
			gramsLabel: 'Vikt (g)',
			dateLabel: 'Datum',
			savedTitle: 'Vikt loggad',
			saved: (grams: number) => `${sv.charts.weightGrams(grams)} · ${sv.common.justNow}`
		},
		edit: {
			title: 'Redigera vikt',
			deleteWeight: 'Radera vikt',
			deleteConfirmPrompt: 'Radera den här vikten? Det går inte att ångra.'
		},
		breastfeeding: {
			title: 'Amning',
			chartAriaLabel: 'Amningsminuter per dag',
			barDetail: (date: string, duration: string) => `${date}: ${duration}`,
			range: {
				sevenDays: '7 dagar',
				thirtyDays: '30 dagar',
				ninetyDays: '90 dagar'
			},
			empty: {
				title: 'Inga amningspass än',
				subtitle: 'Avslutade pass i det här intervallet visas här som ett dagligt diagram.'
			},
			error: 'Kunde inte ladda amningshistoriken.'
		}
	},
	// Utvecklingssprång — se den engelska ordboken för varför formuleringarna är hållna som en
	// vägledning och aldrig som en milstolpe barnet missar. Namnen följer den svenska
	// "X i fokus"-formen som källan använder.
	leaps: {
		title: 'Utvecklingssprång',
		navAria: 'Utvecklingssprång',
		disclaimer: 'En ungefärlig vägledning, inte ett schema. Varje barn har sin egen takt.',
		numbered: (n: number) => `Språng ${n}`,
		status: {
			upcoming: 'På väg',
			ongoing: 'Pågår nu',
			past: 'Passerat',
			inProgress: 'Pågår',
			completed: 'Klart'
		},
		card: {
			startsInDays: (days: number) => (days === 1 ? 'Börjar imorgon' : `Börjar om ${days} dagar`),
			startsToday: 'Börjar idag',
			startedDaysAgo: (days: number) =>
				days === 0
					? 'Började idag'
					: days === 1
						? 'Började igår'
						: `Började för ${days} dagar sedan`,
			openEnded: 'Inget bestämt slut – markera som klart när det passerat'
		},
		actions: {
			markInProgress: 'Markera som påbörjat',
			markCompleted: 'Markera som klart',
			clearMark: 'Rensa',
			saveError: 'Kunde inte spara. Försök igen.'
		},
		overview: {
			birthDateFallback:
				'Datumen utgår från födelsedatumet. Lägg till beräknat födelsedatum för bättre träff.',
			addDueDate: 'Lägg till beräknat födelsedatum',
			dateRange: (start: string, end: string) => `${start} – ${end}`,
			openEndedRange: (start: string) => `Från ${start}`,
			markedBy: (name: string) => `Markerat av ${name}`,
			readMore: 'Läs mer',
			sourceNote:
				'Tidpunkterna på den här skärmen följer babyhjälp.se:s guide till utvecklingssprång.',
			sourceLink: 'Läs mer på babyhjalp.se',
			allPassedTitle: 'Alla tio språng är avklarade',
			allPassedSubtitle: 'Listan finns kvar om du vill titta tillbaka.'
		},
		catalogue: {
			leap1: {
				name: 'Upplevelser i fokus',
				description:
					'Syn, ljud och beröring blir skarpare. Räkna med ett vaknare barn som också lättare blir överväldigat.',
				detail:
					'Runt nu slutar världen vara suddig. Ljus, ljud och beröring kommer fram tydligare, och ett barn som mest sovit börjar verkligen titta på saker. Baksidan är att det ännu inte finns något filter — samma skärpa som gör ett ansikte intressant gör ett stimmigt rum utmattande. Tysta rum, dämpat ljus och hud mot hud gör oftast mer nytta än underhållning.'
			},
			leap2: {
				name: 'Mönster i fokus',
				description:
					'Former och ljud som återkommer börjar hänga ihop. Händerna blir spännande och de första medvetna greppen dyker upp.',
				detail:
					'Upprepning börjar registreras. Barnet märker att en form förblir samma form, att ett ljud kommer tillbaka och — det stora — att händerna som rör sig i utkanten av synfältet hör till dem själva. Räkna med långa stunder av stirrande på de egna fingrarna, de första svepen mot saker inom räckhåll och fler ljud än den nyfödda repertoaren.'
			},
			leap3: {
				name: 'Nyanser i fokus',
				description:
					'Små skillnader i det barnet ser och hör träder fram, och den egna rösten blir något att experimentera med.',
				detail:
					'Fina skillnader dyker upp: mellan två snarlika ljud, två snarlika ansikten, två nyanser av samma färg. Den egna rösten blir en leksak, så räkna med experiment med tonhöjd och volym. Rörelserna blir jämnare — att sträcka sig blir en sträckning i stället för ett kast, och saker åker rakt i munnen, för det är där den bästa informationen finns. Ett kort språng, ofta över inom en vecka.'
			},
			leap4: {
				name: 'Händelser i fokus',
				description:
					'Att en sak leder till en annan börjar falla på plats. Att sträcka sig, gripa och smaka blir tydligt mer avsiktligt.',
				detail:
					'Här landar orsak och verkan. Släpp skeden, skeden faller, någon plockar upp den — och det går att göra om. Synen når ungefär vuxen räckvidd, så andra sidan rummet blir intressant. Greppet blir avsiktligt i stället för reflexmässigt. Ett av de längre sprången, och ofta ett av de jobbigare för sömnen.'
			},
			leap5: {
				name: 'Relationer i fokus',
				description:
					'Avstånd blir verkligt – i, ur, nära, långt bort. Ofta språnget då separation plötsligt betyder mycket.',
				detail:
					'Avstånd blir verkligt. Barnet börjar förstå i, ur, nära och långt bort — och därmed att du kan vara någon annanstans än de. Den insikten är oftast det separationsångest består av, och den kommer samtidigt som rörligheten ökar, precis när de får medlen att följa efter dig. Att gå och komma tillbaka, synligt och ofta, hjälper i regel mer än att smita ut.'
			},
			leap6: {
				name: 'Kategorisering i fokus',
				description:
					'Saker börjar sorteras i sorter. Att ta isär blir en favoritsysselsättning och händerna blir betydligt mer precisa.',
				detail:
					'Saker börjar sorteras i sorter: hundar är en sak, bilar en annan, och en ny hund går att känna igen som hund. Att ta isär är den valda forskningsmetoden. Finmotoriken blir märkbart bättre — pincettgrepp, att med flit släppa saker, att lägga ett föremål i ett annat. Räkna med starka åsikter om mat och mycket testande av vad som hör hemma var.'
			},
			leap7: {
				name: 'Sekvenser i fokus',
				description:
					'Ordning börjar spela roll: att sätta ihop i stället för att plocka isär, och en bestämd åsikt om hur det ska gå till.',
				detail:
					'Ordning börjar spela roll. Där förra språnget handlade om att ta isär handlar det här om att sätta ihop — stapla, stoppa i, passa in — och att göra det i rätt följd. Samma känsla för rätt ordning visar sig som egen vilja: deras sätt är nu något de har, och att bli avbruten mitt i en sekvens är en verklig oförrätt. Att låta dem göra klart, när det går, sparar många tårar.'
			},
			leap8: {
				name: 'Program i fokus',
				description:
					'Hela rutiner förstås som rutiner. "Kan själv" gör entré, tillsammans med humöret som följer med.',
				detail:
					'En rutin förstås som en rutin — inte bara ”vi gör de här sakerna” utan ”så här går påklädning till”, med steg som kan varieras. ”Kan själv” gör entré på allvar, tillsammans med humöret av att vilja göra något man ännu inte riktigt klarar. Att bygga in extra tid är oftast billigare än bråket.'
			},
			leap9: {
				name: 'Principer i fokus',
				description:
					'Regler går att tänka på, och därmed att testa. Räkna med förhandling, rollek och medvetet gränstestande.',
				detail:
					'Regler blir något att tänka på, och därmed att testa — upprepat, och med uppmärksamheten riktad på din reaktion. Rollek börjar, förhandling börjar, och likaså medvetet gränstestande som kan se ut som trots men ligger närmare forskning. Källan ger det här språnget inget tydligt slut; markera som klart när det känns klart.'
			},
			leap10: {
				name: 'System i fokus',
				description:
					'Barnet börjar se sig själv i en familj och tillämpar sina egna regler selektivt. En känsla för tid växer fram.',
				detail:
					'Barnet börjar se sig själv som del av något — en familj, ett hushåll med sitt eget sätt att göra saker — och tillämpar sina egna principer selektivt beroende på var det befinner sig. En tidsuppfattning växer fram: före, efter, sedan, imorgon. Precis som förra språnget har det här inget angivet slut.'
			}
		}
	},
	settings: {
		home: {
			title: 'Inställningar',
			account: 'Konto',
			household: 'Hushåll',
			householdCount: (n: number) => `${n} medlemmar`,
			babies: 'Barn',
			babiesCount: (n: number) => `${n} barn`
		},
		account: {
			title: 'Konto',
			nameLabel: 'Namn',
			emailLabel: 'E-post',
			verified: 'Verifierad',
			languageLabel: 'Språk',
			saveChanges: 'Spara ändringar',
			logOut: 'Logga ut'
		},
		household: {
			title: 'Hushåll',
			you: '(du)',
			admin: 'Admin',
			joined: (date: string) => `Gick med ${date}`,
			remove: 'Ta bort',
			removeConfirmPrompt: (name: string) => `Ta bort ${name} från det här hushållet?`,
			inviteCodeLabel: 'Inbjudningskod',
			shareCode: 'Dela kod',
			rotateCode: 'Byt kod',
			leaveHousehold: 'Lämna hushåll',
			leaveConfirmPrompt: 'Lämna det här hushållet?',
			leaveSoleMemberHelper: 'Du är enda medlemmen – radera hushållet istället för att lämna det.',
			deleteHousehold: 'Radera hushåll',
			deleteHelper: 'Endast tillgängligt när du är enda medlemmen',
			deleteConfirmPrompt:
				'Radera det här hushållet? Det tar bort alla barn och går inte att ångra.',
			tracking: {
				heading: 'Vad vi spårar',
				subtitle: 'Stäng av det du inte loggar. Det som redan loggats finns kvar i tidslinjen.',
				sleep: 'Sömn',
				feed: 'Matningar',
				diaper: 'Blöjor',
				vitaminD: 'D-vitamin',
				leaps: 'Utvecklingssprång',
				leapsHint: 'Döljer språngkortet och skärmen. Det du har markerat sparas.',
				nothingTracked: 'Inget spåras – din startskärm visar bara tidslinjen.',
				warningHeading: 'Påminnelse om D-vitamin',
				warningEnabled: 'Varna om dosen är sen',
				warningDisabledHint: 'Slå på spårning av D-vitamin för att använda påminnelsen.',
				warningHourLabel: 'Varna från',
				warningHourOption: (hour: number) => `${String(hour).padStart(2, '0')}:00`,
				saveError: 'Kunde inte spara. Försök igen.'
			}
		},
		babies: {
			title: 'Barn',
			born: (date: string, age: string) => `Född ${date} · ${age}`,
			addBaby: '+ Lägg till barn'
		},
		editBaby: {
			title: 'Redigera barn',
			saveChanges: 'Spara ändringar',
			removeBaby: 'Ta bort barn',
			removeConfirmPrompt: 'Ta bort det här barnet? Det går inte att ångra.'
		}
	}
};
