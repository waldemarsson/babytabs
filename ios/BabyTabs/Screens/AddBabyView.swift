import BabyTabsCore
import SwiftUI

/// `routes/onboarding/baby` with the PWA's `BabyForm.svelte`. Dates are native pickers pinned to
/// the Stockholm calendar (spec D6), so the day shown is the `yyyy-MM-dd` sent.
struct AddBabyView: View {
    let session: AppSession
    /// Set where there is no way back to the choice: opens the join screen (SWF-198).
    var joinInstead: (() -> Void)?

    /// Fixed when the screen opens, like the PWA form's `mountedAt`.
    private let today = OnboardingRules.today()
    @State private var name = ""
    @State private var birthDate = OnboardingRules.today()
    @State private var dueDate: String?
    @State private var saving = false
    @State private var error: FlowError?
    @State private var importResult: ImportBackupResult?
    @Environment(\.palette) private var palette

    var body: some View {
        GroupedList {
            ScreenHeader(title: "Add your baby", subtitle: Text("You can add more babies later."))
                .padding(.top, 12)
                .clearRow()
            Section("Name") {
                TextField("Baby's name", text: $name)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("babyNameField")
            }
            Section {
                BabyDateRows(today: today, birthDate: $birthDate, dueDate: $dueDate)
            }
            ErrorText(error: error).clearRow()
        }
        .safeAreaInset(edge: .bottom) {
            BottomAction {
                VStack(spacing: 12) {
                    Button(action: save) {
                        PendingLabel(title: Self.addTitle(name: name), pending: saving)
                            .lineLimit(1)
                            .padding(.horizontal, 16)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(newBaby == nil)
                    .accessibilityIdentifier("addBabyButton")
                    // Moving from the NAS server: bring the babies and their history instead.
                    ImportBackupButton(session: session, title: "I have a backup to import", result: $importResult)
                        .frame(maxWidth: .infinity)
                    if let joinInstead {
                        Button("Join a household instead", action: joinInstead)
                            .tint(palette.sage)
                            .accessibilityIdentifier("joinInsteadButton")
                    }
                }
            }
        }
        .disabled(saving)
    }

    /// "Add Freja" once a name is typed.
    static func addTitle(name: String) -> LocalizedStringKey {
        OnboardingRules.trimmedName(name).map { "Add \($0)" } ?? "Add baby"
    }

    /// Sage until someone picks another color on the baby's page in Settings.
    private var newBaby: NewBaby? {
        OnboardingRules.newBaby(name: name, birthDate: birthDate, dueDate: dueDate, avatarColor: .sage, today: today)
    }

    private func save() {
        guard let baby = newBaby, !saving else { return }
        saving = true
        error = nil
        Task {
            do throws(FlowError) {
                try await session.addBaby(baby)
            } catch {
                self.error = error
            }
            saving = false
        }
    }
}

/// The birth date and optional due date rows, each with its error below it: shared by onboarding's Add
/// your baby and Settings' Add baby and baby page.
struct BabyDateRows: View {
    let today: String
    @Binding var birthDate: String
    @Binding var dueDate: String?
    @Environment(\.palette) private var palette

    var body: some View {
        dateField("Birth date", date: $birthDate, in: OnboardingRules.birthDateRange(today: today))
            .accessibilityIdentifier("birthDatePicker")
        if let message = OnboardingRules.birthDateError(birthDate, today: today)?.message {
            fieldError(message)
        }
        if dueDate != nil {
            dateField("Due date", date: Binding(get: { dueDate ?? birthDate }, set: { dueDate = $0 }), in: dueDateRange)
                .accessibilityIdentifier("dueDatePicker")
            if let message = OnboardingRules.dueDateError(dueDate, birthDate: birthDate)?.message {
                fieldError(message)
            }
            Button("Remove due date", role: .destructive) { dueDate = nil }
                .foregroundStyle(palette.danger)
                .accessibilityIdentifier("removeDueDateButton")
        } else {
            // Seeded from the birth date: a due date is always near it.
            Button {
                dueDate = birthDate
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Due date").foregroundStyle(palette.textPrimary)
                        Text("Only if born early or late")
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer(minLength: 8)
                    Text("Add").foregroundStyle(palette.textSecondary)
                }
                .contentShape(.rect)
            }
            .accessibilityIdentifier("addDueDateButton")
        }
    }

    /// Wider than the birth-date range: a baby born early has a due date still ahead.
    private var dueDateRange: ClosedRange<String> {
        OnboardingRules.birthDateRange(today: today)
            .lowerBound...String(format: "%04d-12-31", (Int(today.prefix(4)) ?? 0) + 1)
    }

    private func dateField(_ title: LocalizedStringKey, date: Binding<String>, in range: ClosedRange<String>)
        -> some View
    {
        DatePicker(
            title,
            selection: Binding(
                get: { Self.instant(date.wrappedValue) }, set: { date.wrappedValue = AppTimeZone.appDateString(at: $0) }
            ),
            in: Self.instant(range.lowerBound)...Self.instant(range.upperBound),
            displayedComponents: .date
        )
        .environment(\.timeZone, Self.appCalendar.timeZone)
        .environment(\.calendar, Self.appCalendar)
    }

    private func fieldError(_ message: LocalizedStringKey) -> some View {
        Text(message)
            .font(Theme.Fonts.caption)
            .foregroundStyle(palette.danger)
            .accessibilityIdentifier("fieldError")
    }

    /// Gregorian in the app's zone (Stockholm, or the device's with "Same as iPhone"), read
    /// fresh so a switch applies without relaunch.
    private static var appCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = AppTimeZone.current
        return calendar
    }

    /// Stockholm midnight of a `yyyy-MM-dd` day; every caller passes a valid one.
    private static func instant(_ date: String) -> Date {
        (try? AppTimeZone.dayRange(date).start) ?? .now
    }
}

extension AvatarColor {
    /// The swatch hex from `BabyForm.svelte`.
    var color: Color {
        switch self {
        case .sage: Theme.Colors.sage
        case .peach: Theme.Colors.peach
        case .blue: Theme.Colors.diaperPee
        case .lavender: Theme.Colors.lavender
        }
    }

    var name: LocalizedStringKey {
        switch self {
        case .sage: "Sage"
        case .peach: "Peach"
        case .blue: "Blue"
        case .lavender: "Lavender"
        }
    }
}
