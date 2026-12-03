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
			previousDayMarker: 'dagen innan',
			nextDayMarker: 'till idag',
			partialDuration: (dayShare: string, total: string) => `${dayShare} (${total})`,
			sleepGroup: (duration: string, count: number) => `${duration} · ${count} sömnpass`,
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
			changeStart: 'Ändra starttid',
			startInFuture: 'Starttiden kan inte ligga i framtiden.',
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
			breastfeeding: 'Amning',
			sleep: 'Sömn'
		},
		range: {
			sevenDays: '7 dagar',
			thirtyDays: '30 dagar',
			ninetyDays: '90 dagar'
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
			empty: {
				title: 'Inga amningspass än',
				subtitle: 'Avslutade pass i det här intervallet visas här som ett dagligt diagram.'
			},
			error: 'Kunde inte ladda amningshistoriken.'
		},
		sleep: {
			title: 'Sömn',
			chartAriaLabel: 'Sömn per dag',
			barDetail: (date: string, duration: string) => `${date}: ${duration}`,
			empty: {
				title: 'Ingen sömn loggad än',
				subtitle: 'Avslutad sömn i det här intervallet visas här som ett dagligt diagram.'
			},
			error: 'Kunde inte ladda sömnhistoriken.'
		}
	},
	// Utvecklingssprång — se den engelska ordboken för varför formuleringarna är hållna som en
	// vägledning och aldrig som en milstolpe barnet missar. Namnen följer den svenska
	// "X i fokus"-formen som källan använder.
	leaps: {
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
						: `Började för ${days} dagar sedan`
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
			readMore: 'Läs mer'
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
	// Veckovisa utvecklingsnoteringar — vad som förändras hos bebisen just nu, vecka för vecka och
	// sedan månad för månad. Åldrarna kommer från Rikshandboken i barnhälsovård och 1177; läsningen
	// mellan deras nyckelåldrar är appens egen, vilket är varför varje post är mjuk i tiden och
	// ingen påstår en daterad händelse. Bara posterna som ligger på en av Rikshandbokens
	// nyckelåldrar (vecka 4, 7, 26, 44 och månad 18) nämner BVC — de övriga lånar inte auktoritet
	// de saknar. Hållpunkterna bor i `development-notes.ts`; allt en förälder läser bor här.
	development: {
		title: 'Utveckling',
		navAria: 'Utveckling',
		blockAria: 'Vad som förändras den här veckan',
		weekLabel: (n: number) => `Vecka ${n}`,
		monthLabel: (n: number) => `Månad ${n}`,
		overview: {
			now: 'Nu',
			upcoming: 'Snart',
			past: 'Tidigare',
			sourceNote: 'Åldrarna här följer Rikshandboken i barnhälsovård och 1177.',
			sourceOwnWords: 'Veckorna däremellan är vår egen läsning.',
			disclaimer: 'Alla barn utvecklas i sin egen takt. Det här är en guide, inte en checklista.',
			allDoneTitle: 'Förbi den sista noteringen',
			allDoneSubtitle: 'Listan ligger kvar om du vill se tillbaka på den.'
		},
		notes: {
			week0: {
				name: 'De första dygnen',
				body: 'De första dygnen är mest sömn, värme och hud. Din bebis ser skarpast på ungefär det avstånd som finns mellan era ansikten när du håller hen, och känner redan igen din röst. Ingenting här behöver övas.'
			},
			week1: {
				name: 'Hud och doft',
				body: 'Doften gör mycket av jobbet så här tidigt — din bebis känner din långt innan hen ser dig tydligt. Ljud skrämmer lätt och lugnar sig lika snabbt i famnen. Att vara nära är hela grejen just nu.'
			},
			week2: {
				name: 'Ansiktets avstånd',
				body: 'Ansikten slår allt annat, och det skarpaste seendet ligger ungefär en underarm bort. Tydliga kontraster håller kvar blicken längre än mjuka mönster. Du gör redan det som spelar roll varje gång du tittar tillbaka.'
			},
			week3: {
				name: 'Blicken följer',
				body: 'Runt den här tiden börjar blicken följa något som rör sig långsamt förbi, tappa det, och hitta det igen. Det kostar riktig ansträngning, så det kommer och går. Långsamt är det som gör det möjligt.'
			},
			week4: {
				name: 'Kontakt och lugn',
				body: 'Vid ungefär en månad fäster de flesta blicken på ett ansikte, reagerar på ett plötsligt ljud och lugnar sig av en känd röst — det som fyraveckorsbesöket på BVC tittar efter. De vakna stunderna är fortfarande korta och oregelbundna. Det du lagt märke till hemma är värt att säga högt där.'
			},
			week5: {
				name: 'Ljud får svar',
				body: 'Någon gång nu kommer de första vokalljuden — långa, öppna och riktade mot dig snarare än ut i luften. Lämnar du en paus efter ett av dem kommer det ofta ett till. Den pausen är där samtalet börjar.'
			},
			week6: {
				name: 'Blicken stannar kvar',
				body: 'Ögonkontakten börjar räcka längre än en blick, och det blir tydligare att det är just dig hen tittar på. De vakna stunderna växer med den. Att bli betraktad så noga är tröttsamt för er båda.'
			},
			week7: {
				name: 'Det första leendet',
				body: 'Någon gång mellan sex och åtta veckor kommer leendet som är riktat mot dig och inte ett reflexleende i sömnen — det som BVC frågar om vid det här besöket. Det kommer lättast när ni är nära och ostörda. Det är också det första hen kan göra för att ändra hur du känner dig.'
			},
			week8: {
				name: 'Samtal utan ord',
				body: 'Ljud, pauser och miner börjar ordna sig i turer. Vänta efter varje läte, så kommer det oftast ett svar. Det här är språk långt innan några ord finns i det.'
			},
			week9: {
				name: 'Färgerna kommer fram',
				body: 'Under de här veckorna börjar världen sortera sig i färger i stället för i ljust och mörkt. Starka, tydliga färger går fram först; pasteller dröjer. Svartvita böcker slutar vara de enda som är värda att hålla upp.'
			},
			week10: {
				name: 'Händerna möts',
				body: 'Någon gång nu hittar händerna varandra på mitten och blir granskade som något nytt. Att föra ihop dem är ett steg mot att föra dem till en leksak. Det behöver inte uppmuntras — det kommer av sig självt.'
			},
			week11: {
				name: 'Ljud får riktning',
				body: 'Ett ljud från sidan börjar vrida huvudet och inte bara ögonen. Det går långsamt i början, och hamnar ofta lite fel. Att prata därifrån du råkar stå ger något att öva mot.'
			},
			week12: {
				name: 'Huvudet lyfter',
				body: 'På magen börjar huvudet komma upp och stanna uppe en stund. 1177 ger det här ett brett spann — någonstans mellan en och fem månader — så bredden är det normala, inte ett schema. Kort och ofta slår långt och olyckligt.'
			},
			week13: {
				name: 'Att sträcka sig',
				body: 'Att slå efter saker kommer långt före att greppa dem, och missar mest. Något som hänger inom räckhåll får mycket användning. Missarna är övningen.'
			},
			week14: {
				name: 'Allt till munnen',
				body: 'Munnen blir det viktigaste redskapet för att ta reda på vad något är. Det handlar om undersökning, inte om hunger. Det är också nu det börjar spela roll vad som ligger på golvet.'
			},
			week15: {
				name: 'Skratt på riktigt',
				body: 'Skrattet blir ett riktigt ljud runt den här tiden, och det går att upprepa — vilket betyder att det kommer att upprepas. Det som orsakade det testas direkt igen. Det gör du också.'
			},
			week16: {
				name: 'Ett grepp med avsikt',
				body: 'Greppandet slutar vara en reflex och börjar bli riktat, även om 1177 ger det viljemässiga greppet ett spann från två till sex månader. Hår, glasögon och det som ligger på din tallrik är alla lovliga mål. Inget löst är säkert härifrån.'
			},
			week17: {
				name: 'Rullningen närmar sig',
				body: 'Att gunga, vrida sig och sparka över på sidan kommer oftast före själva rullningen. Första gången händer ofta när ingen tittar. Skötbordet slutar vara någonstans man går ifrån.'
			},
			week18: {
				name: 'Ansikten hen känner',
				body: 'Kända ansikten börjar få ett annat mottagande än nya. Det handlar om igenkänning, inte om blyghet — den kommer senare. Besökare kan behöva ta det långsammare än de tänkt sig.'
			},
			week19: {
				name: 'Två händer, en sak',
				body: 'Saker börjar hållas med båda händerna, vändas på och granskas från mer än ett håll. Att vrida runt något är hur det blir begripligt. Enkla saker fungerar bättre än roriga för det här.'
			},
			week20: {
				name: 'Rullar runt',
				body: 'Någonstans i spannet tre till åtta månader rullar de flesta åt ett håll, och så småningom åt det andra. Vissa gör det en gång och tappar sedan intresset i veckor. Golvyta betyder mer än utrustning.'
			},
			week21: {
				name: 'Röster och humör',
				body: 'Ditt tonfall landar innan dina ord gör det — en skarp röst registreras, en varm lugnar. Hens egna ljud börjar också bära humör. Det är värt att lägga märke till hur mycket som redan avläses.'
			},
			week22: {
				name: 'Sitter med stöd',
				body: 'Uppallad ser världen annorlunda ut, och händerna blir lediga i sittande. 1177 lägger att sitta med stöd någonstans mellan fyra och nio månader. Tid på golvet är det som bygger det.'
			},
			week23: {
				name: 'Joller med kanter',
				body: 'Konsonanterna kommer och gör jollret till stavelser — ba, da, ga, upprepade för ljudets skull. Att härma tillbaka ger oftast en runda till. Det är övning, och den vill ha publik.'
			},
			week24: {
				name: 'Tittar när du äter',
				body: 'Måltiderna följs noga, och händerna sträcker sig efter det som ligger på din tallrik. Intresse kommer före mognad, och de två är inte samma sak. Att titta på är hur det börjar.'
			},
			week25: {
				name: 'Byter hand',
				body: 'Något som hålls i den ena handen börjar ta sig över till den andra, med flit. Det låter litet och är det inte — det kräver två händer som följer samma plan. Att hålla två saker samtidigt kommer strax efter.'
			},
			week26: {
				name: 'Ett halvår',
				body: 'Runt ett halvår sitter många med stöd, rullar åt något håll, sträcker sig efter det de vill ha och flyttar över det från hand till hand, samtidigt som jollret får konsonanter. Det här är en av åldrarna då BVC tittar närmare, så det är ett bra tillfälle att summera vad du själv lagt märke till. Spridningen mellan barn är stor och helt vanlig.'
			},
			week28: {
				name: 'Sitter stadigare',
				body: 'Sittandet börjar hålla utan händerna ute för balans, även om det fortfarande välter regelbundet. 1177 ger sittande utan stöd ett spann på fem till tio månader. Något mjukt bakom sparar en hel del dramatik.'
			},
			week30: {
				name: 'Att ta sig fram',
				body: 'Åla, rulla, hasa — metoden spelar långt mindre roll än avsikten. 1177 påpekar att en del barn hoppar över krypandet helt och går direkt till att gå. Allt som förflyttar räknas.'
			},
			week32: {
				name: 'Hör sitt namn',
				body: 'Det egna namnet börjar dra uppmärksamheten ur vad som än pågår. Det fungerar bäst när det inte konkurrerar med så mycket. Att använda det före en fråga i stället för mitt i den hjälper.'
			},
			week34: {
				name: 'Reser sig upp',
				body: 'Möblerna blir ett redskap, och att resa sig visar sig vara lättare än att sätta sig ner igen — vilket oftast är hur du får veta om det. 1177 lägger det här någonstans mellan sex och sexton månader. Det som är lågt och stabilt är det som används.'
			},
			week36: {
				name: 'Finns kvar ändå',
				body: 'Något som försvinner ur synfältet börjar letas efter i stället för glömmas bort. Det är också därför det blir jobbigare att lämna rummet ett tag. Titt-ut är samma idé, lekt för nöjes skull.'
			},
			week38: {
				name: 'Pekar på saker',
				body: 'Pekandet börjar handla om att visa dig något snarare än att få det. Att följa pekningen och sätta ord på det som finns där är hela svaret. Det är ett av de första riktiga samtalen ni delar.'
			},
			week40: {
				name: 'Går längs möbler',
				body: 'Sidsteg längs soffan kommer långt före steg tvärs över rummet. Bara fötter greppar bättre än strumpor på de flesta golv. Att ramla är en del av metoden, inte ett misslyckande i den.'
			},
			week42: {
				name: 'Härmar dig',
				body: 'Att torka, borsta, peta på en telefon — runt den här tiden börjar allt du gör härmas, uppriktigt och dåligt. Att bli härmad är ett effektivt sätt att upptäcka sina egna vanor. Det gör också vanliga sysslor kortvarigt intressanta.'
			},
			week44: {
				name: 'Pincettgreppet',
				body: 'Greppet förfinas någon gång nu — tumme och pekfinger i stället för hela handen, något 1177 lägger mellan nio och tolv månader och som gör varenda smula på golvet till ett projekt. Runt tio månader tittar BVC på hur din bebis rör sig, leker och tar kontakt. Små föremål förtjänar en extra titt nu.'
			},
			week46: {
				name: 'Orden är på väg',
				body: 'Ljud börjar sätta sig till något som betyder samma sak varje gång, ofta långt innan det låter som ett ord. Förståelsen ligger långt före talet. Att sätta ord på det hen redan tittar på ger mer än att förhöra.'
			},
			week48: {
				name: 'Förstår nej',
				body: 'Ett tydligt nej börjar registreras, även om att rätta sig efter det är en annan förmåga som kommer senare. Färre nej och mer undanflyttat är oftast det lättare bytet. Konsekvens betyder mer än volym.'
			},
			week50: {
				name: 'Står själv',
				body: 'Några sekunders stående utan att hålla i sig dyker oftast upp före första steget. Det slutar ofta i ett förvånat sittande. 1177 lägger att gå själv någonstans mellan åtta och arton månader.'
			},
			month12: {
				name: 'Ettårsdagen',
				body: 'Efter ett år är spridningen mellan barn som störst — några går och har ett ord, andra gör ingetdera, och båda är vanliga. Det de delar är avsikt: de vill ha något bestämt och låter dig veta det. Att jämföra är det minst användbara som finns att göra.'
			},
			month13: {
				name: 'De första stegen',
				body: 'Gåendet kommer någonstans i ett mycket brett spann, och de första stegen är oftast ett vinglande mellan två personer. Händerna går upp för balans, inte för hjälp. Skor är för utomhus; inomhus gör bara fötter mer nytta.'
			},
			month14: {
				name: 'Ord som betyder',
				body: 'En handfull ord börjar betyda samma sak varje gång, även när de bara halvt låter som ord. Förståelsen ligger fortfarande långt före talet. Att upprepa tillbaka vad hen menade, i sin helhet, är det som gör jobbet.'
			},
			month15: {
				name: 'Visar och delar',
				body: 'Saker börjar bäras fram till dig — en sten, en strumpa, något oidentifierbart. Poängen är delandet, inte föremålet. Att ta emot ordentligt är hela leken.'
			},
			month16: {
				name: 'Klättrar överallt',
				body: 'Allt med en höjd brukar bli en väg upp vid den här tiden. Omdömet ligger långt efter förmågan i det här skedet. Att möblera om det klättringsbara är lättare än att titta oavbrutet.'
			},
			month17: {
				name: 'Låtsasleken börjar',
				body: 'En tom kopp börjar drickas ur, en telefon pratas i. Att låtsas kräver att hålla en sak i huvudet medan man tittar på en annan, och det är nytt. Att haka på är bättre än att rätta.'
			},
			month18: {
				name: 'Ord och egen vilja',
				body: 'Runt arton månader har de flesta ord som betyder samma sak varje gång och förstår betydligt fler, och BVC tittar på språk, lek och kontakt vid det här besöket. Leken blir låtsaslek, och viljan kommer samtidigt. Att veta vad man vill innan man kan säga det är frustrerande, och det märks.'
			},
			month19: {
				name: 'Stora känslor',
				body: 'Känslorna kommer i full storlek utan något sätt att förklara dem. Att vänta ut det i närheten fungerar oftast bättre än att resonera sig igenom det. Det går över fortare med sällskap än med instruktioner.'
			},
			month20: {
				name: 'Två ord ihop',
				body: 'Två ord börjar komma som ett par — mer mjölk, pappa sko. Det här är grammatik som startar, inte bara ordförråd som växer. Att bygga ut det till en hel mening är det användbara svaret.'
			},
			month21: {
				name: 'Gör det själv',
				body: 'Skor, skedar, blixtlås — allt blir något att försöka med själv, dåligt och långsamt. Att lägga in tid för försöket sparar bråket. Hjälp som erbjuds innan den efterfrågas avvisas oftast.'
			},
			month22: {
				name: 'Andra barn',
				body: 'Andra barn börjar iakttas noga, och lekas bredvid snarare än med. Att dela med sig ligger fortfarande utanför räckhåll ett tag till. Två likadana saker förebygger det mesta.'
			},
			month23: {
				name: 'Sorterar och staplar',
				body: 'Saker börjar sättas i ordning — efter storlek, efter färg, efter någon egen regel. Att bli avbruten mitt i en sekvens är en verklig oförrätt. Att låta den bli klar går oftast fortare än alternativet.'
			},
			month24: {
				name: 'Två år',
				body: 'Efter två år börjar meningarna komma, låtsasleken har handling och åsikterna är bestämda. Härifrån går förändringarna långsammare och mindre efter schema, och det är där den här listan slutar. Det som följer mäts bättre i månader än i veckor.'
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
				development: 'Utveckling',
				developmentHint:
					'Döljer veckans notering på startsidan och utvecklingsskärmen. Det du har markerat sparas.',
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
