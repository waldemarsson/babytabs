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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(title: "Add your baby", subtitle: Text("You can add more babies later."))
                BabyFormFields(today: today, name: $name, birthDate: $birthDate, dueDate: $dueDate, avatarColor: $avatarColor)
                ErrorText(error: error)
                Button(action: save) { PendingLabel(title: "Add baby", pending: saving) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(newBaby == nil)
                    .padding(.top, 8)
                    .accessibilityIdentifier("addBabyButton")
            }
            .screenLayout()
        }
        .background(Theme.Colors.bg)
        .scrollDismissesKeyboard(.interactively)
        .disabled(saving)
    }

    private var newBaby: NewBaby? {
        OnboardingRules.newBaby(name: name, birthDate: birthDate, dueDate: dueDate, avatarColor: avatarColor, today: today)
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

    var body: some View {
        avatar
        FormField(label: "Baby's name") {
            TextField("Baby's name", text: $name)
                .autocorrectionDisabled()
                .accessibilityIdentifier("babyNameField")
        }
        dateField("Birth date", date: $birthDate, in: OnboardingRules.birthDateRange(today: today))
            .accessibilityIdentifier("birthDatePicker")
        if let message = OnboardingRules.birthDateError(birthDate, today: today)?.message {
            fieldError(message)
        }
        dueDateSection
        swatches
    }

    /// Wider than the birth-date range: a baby born early has a due date still ahead.
    private var dueDateRange: ClosedRange<String> {
        OnboardingRules.birthDateRange(today: today).lowerBound...String(format: "%04d-12-31", (Int(today.prefix(4)) ?? 0) + 1)
    }

    private var avatar: some View {
        Text(verbatim: name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?")
            .font(.custom(Theme.fontFamily, size: 28, relativeTo: .title).weight(.heavy))
            .foregroundStyle(Theme.Colors.bg)
            .frame(width: 68, height: 68)
            .background(avatarColor.color, in: .circle)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var dueDateSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            label("Due date (optional)")
            if dueDate != nil {
                dateField(nil, date: Binding(get: { dueDate ?? birthDate }, set: { dueDate = $0 }), in: dueDateRange)
                    .accessibilityIdentifier("dueDatePicker")
                Button("Remove due date") { dueDate = nil }
                    .buttonStyle(TextActionStyle())
                    .accessibilityIdentifier("removeDueDateButton")
                if let message = OnboardingRules.dueDateError(dueDate, birthDate: birthDate)?.message {
                    fieldError(message)
                }
            } else {
                // Seeded from the birth date: a due date is always near it.
                Button("+ Add a due date") { dueDate = birthDate }
                    .buttonStyle(TextActionStyle())
                    .accessibilityIdentifier("addDueDateButton")
                Text("Only needed if your baby arrived early or late. Used to time development leaps.")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
    }

    private var swatches: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("Avatar color")
            HStack(spacing: 14) {
                ForEach(AvatarColor.allCases, id: \.self) { color in
                    Button { avatarColor = color } label: {
                        Circle()
                            .fill(color.color)
                            .frame(width: 34, height: 34)
                            .padding(3)
                            .overlay(Circle().strokeBorder(avatarColor == color ? color.color.opacity(0.45) : .clear, lineWidth: 3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(color.name))
                    .accessibilityAddTraits(avatarColor == color ? .isSelected : [])
                    .accessibilityIdentifier("swatch-\(color.rawValue)")
                }
            }
        }
    }

    private func dateField(_ title: LocalizedStringKey?, date: Binding<String>, in range: ClosedRange<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { label(title) }
            DatePicker(
                title ?? "Due date (optional)",
                selection: Binding(get: { Self.instant(date.wrappedValue) }, set: { date.wrappedValue = AppTimeZone.appDateString(at: $0) }),
                in: Self.instant(range.lowerBound)...Self.instant(range.upperBound),
                displayedComponents: .date
            )
            .labelsHidden()
            .tint(Theme.Colors.sage)
            .environment(\.timeZone, Self.stockholm.timeZone)
            .environment(\.calendar, Self.stockholm)
        }
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(Theme.Fonts.micro)
            .textCase(.uppercase)
            .foregroundStyle(Theme.Colors.textTertiary)
    }

    private func fieldError(_ message: LocalizedStringKey) -> some View {
        Text(message)
            .font(Theme.Fonts.secondary)
            .foregroundStyle(Theme.Colors.danger)
            .accessibilityIdentifier("fieldError")
    }

    private static let stockholm: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: AppTimeZone.id)!
        return calendar
    }()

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
