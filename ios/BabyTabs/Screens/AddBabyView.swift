import BabyTabsCore
import SwiftUI

/// `routes/onboarding/baby` with the PWA's `BabyForm.svelte`. Dates are native pickers pinned to
/// the Stockholm calendar (spec D6), so the day shown is the `yyyy-MM-dd` sent.
struct AddBabyView: View {
    let session: AppSession

    /// Fixed when the screen opens, like the PWA form's `mountedAt`.
    private let today = OnboardingRules.today()
    @State private var name = ""
    @State private var birthDate = OnboardingRules.today()
    @State private var dueDate: String?
    @State private var avatarColor = AvatarColor.sage
    @State private var saving = false
    @State private var error: FlowError?

    var body: some View {
        GroupedList {
            ScreenHeader(title: "Add your baby", subtitle: Text("You can add more babies later."))
                .padding(.top, 12)
                .clearRow()
            BabyFormFields(
                today: today, name: $name, birthDate: $birthDate, dueDate: $dueDate, avatarColor: $avatarColor)
            ErrorText(error: error).clearRow()
        }
        .safeAreaInset(edge: .bottom) {
            BottomAction {
                VStack(spacing: 12) {
                    Button(action: save) { PendingLabel(title: "Add baby", pending: saving) }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(newBaby == nil)
                        .accessibilityIdentifier("addBabyButton")
                    // Moving from the NAS server: bring the babies and their history instead.
                    ImportBackupButton(session: session)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .disabled(saving)
    }

    private var newBaby: NewBaby? {
        OnboardingRules.newBaby(
            name: name, birthDate: birthDate, dueDate: dueDate, avatarColor: avatarColor, today: today)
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

/// The PWA's `BabyForm.svelte` fields, shared by onboarding's Add your baby and Settings' Add and
/// Edit baby: avatar preview, name, birth date, optional due date and avatar color, with the
/// field-level date errors.
struct BabyFormFields: View {
    let today: String
    @Binding var name: String
    @Binding var birthDate: String
    @Binding var dueDate: String?
    @Binding var avatarColor: AvatarColor
    @Environment(\.palette) private var palette

    var body: some View {
        avatar.clearRow()
        Section("Baby's name") {
            TextField("Baby's name", text: $name)
                .autocorrectionDisabled()
                .accessibilityIdentifier("babyNameField")
        }
        Section {
            dateField("Birth date", date: $birthDate, in: OnboardingRules.birthDateRange(today: today))
                .accessibilityIdentifier("birthDatePicker")
        } footer: {
            if let message = OnboardingRules.birthDateError(birthDate, today: today)?.message {
                fieldError(message)
            }
        }
        Section {
            if dueDate != nil {
                dateField(
                    "Due date", date: Binding(get: { dueDate ?? birthDate }, set: { dueDate = $0 }), in: dueDateRange
                )
                .accessibilityIdentifier("dueDatePicker")
                Button("Remove due date", role: .destructive) { dueDate = nil }
                    .foregroundStyle(palette.danger)
                    .accessibilityIdentifier("removeDueDateButton")
            } else {
                // Seeded from the birth date: a due date is always near it.
                Button {
                    dueDate = birthDate
                } label: {
                    Label("Add a due date", systemImage: "plus")
                }
                .accessibilityIdentifier("addDueDateButton")
            }
        } header: {
            Text("Due date (optional)")
        } footer: {
            if let message = OnboardingRules.dueDateError(dueDate, birthDate: birthDate)?.message {
                fieldError(message)
            } else if dueDate == nil {
                Text("Only needed if your baby arrived early or late. Used to time development leaps.")
            }
        }
        Section("Avatar color") { swatches }
    }

    /// Wider than the birth-date range: a baby born early has a due date still ahead.
    private var dueDateRange: ClosedRange<String> {
        OnboardingRules.birthDateRange(today: today)
            .lowerBound...String(format: "%04d-12-31", (Int(today.prefix(4)) ?? 0) + 1)
    }

    private var avatar: some View {
        Text(verbatim: name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?")
            .font(.title.weight(.heavy))
            .foregroundStyle(palette.bg)
            .frame(width: 68, height: 68)
            .background(palette.isDim ? palette.sage : avatarColor.color, in: .circle)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    private var swatches: some View {
        HStack(spacing: 14) {
            ForEach(AvatarColor.allCases, id: \.self) { color in
                Button {
                    avatarColor = color
                } label: {
                    Circle()
                        // Ultra-Dim keeps the four colors apart, dimmed, with an amber ring for the pick.
                        .fill(color.color.opacity(palette.isDim ? 0.4 : 1))
                        .frame(width: 34, height: 34)
                        .padding(3)
                        .overlay(
                            Circle().strokeBorder(
                                avatarColor == color
                                    ? (palette.isDim ? UltraDim.amber : color.color.opacity(0.45)) : .clear,
                                lineWidth: 3))
                }
                // Borderless: each swatch takes its own tap, not the whole row.
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(color.name))
                .accessibilityAddTraits(avatarColor == color ? .isSelected : [])
                .accessibilityIdentifier("swatch-\(color.rawValue)")
            }
        }
        .padding(.vertical, 4)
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
            .foregroundStyle(palette.danger)
            .accessibilityIdentifier("fieldError")
    }

    /// Gregorian in the app's zone (Stockholm, or the device's with "Follow device timezone"), read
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
