import SwiftUI

/// I1's only screen: proves the theme, the strings, the configured API URL and the client end to
/// end. I2 replaces it with sign-in.
struct PlaceholderView: View {
    let baseURL: URL
    let health: HealthCheck
    @Bindable var language: LanguageSetting

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.cardStack) {
            Text(verbatim: "BabyTabs")
                .font(Theme.Fonts.screenTitle)
                .foregroundStyle(Theme.Colors.textPrimary)

            VStack(alignment: .leading, spacing: 12) {
                label("Server")
                Text(verbatim: baseURL.absoluteString)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityIdentifier("apiBaseURL")
                Theme.Colors.divider.frame(height: 1)
                label("Status")
                HStack(spacing: 12) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 12, height: 12)
                        .accessibilityHidden(true)
                    status
                        .font(Theme.Fonts.hero)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .accessibilityIdentifier("healthStatus")
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))

            Button {
                health.check()
            } label: {
                Text("Try again")
                    .font(Theme.Fonts.button)
                    .foregroundStyle(Theme.Colors.sageTextOn)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.Colors.sage, in: .capsule)
            }
            .accessibilityIdentifier("retryButton")

            Picker("Language", selection: Binding(get: { language.code }, set: language.setLanguage)) {
                // Each language named in itself, like the PWA's picker.
                Text(verbatim: "English").tag("en")
                Text(verbatim: "Svenska").tag("sv")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("languagePicker")

            Spacer()
        }
        .padding(.horizontal, Theme.Spacing.screenHorizontal)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.bg)
        .task { health.check() }
    }

    private func label(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(Theme.Fonts.micro)
            .textCase(.uppercase)
            .foregroundStyle(Theme.Colors.textTertiary)
    }

    @ViewBuilder private var status: some View {
        switch health.state {
        case .checking: Text("Checking…")
        case .ok: Text("OK")
        case .failed(.unreachable): Text("Can't reach BabyTabs")
        case .failed(.server(let status)), .failed(.http(let status, _)): Text("Something went wrong (\(status))")
        case .failed: Text("Something went wrong")
        }
    }

    private var statusColor: Color {
        switch health.state {
        case .checking: Theme.Colors.textTertiary
        case .ok: Theme.Colors.sage
        case .failed: Theme.Colors.danger
        }
    }
}
