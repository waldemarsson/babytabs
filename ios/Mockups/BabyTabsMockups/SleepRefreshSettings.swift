import SwiftUI

// Sleep Refresh captures 12–13: the new Settings toggles (SWF-69 reminders, SWF-71 timezone,
// SWF-68 Ultra-Dim) and the calm local notifications as they land on the Lock Screen.

struct SRSettings: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    toggle("Nap heads-up", symbol: "moon.zzz", tint: SR.sleep, on: true)
                    HStack {
                        Text(verbatim: "Before the nap window").font(.subheadline).foregroundStyle(SR.textSecondary)
                        Spacer()
                        Picker(selection: .constant(20)) {
                            ForEach([15, 20, 30], id: \.self) { Text(verbatim: "\($0) min").tag($0) }
                        } label: {
                            EmptyView()
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 190)
                    }
                    toggle(
                        "Bedtime wind-down", symbol: "bed.double", tint: SR.night, on: true,
                        detail: "30 min before the bedtime window")
                    toggle("Vitamin D reminder", symbol: "sun.max", tint: SR.vitaminD, on: true)
                    HStack {
                        Text(verbatim: "Time").font(.subheadline).foregroundStyle(SR.textSecondary)
                        Spacer()
                        pill("09:00")
                    }
                } header: {
                    Text(verbatim: "Reminders")
                } footer: {
                    Text(verbatim: "Gentle, local notifications from this iPhone.")
                }
                Section {
                    toggle(
                        "Ultra-Dim Night Mode", symbol: "moon.haze", tint: SR.amber, on: false,
                        detail: "Black screen, warm amber text")
                    toggle("On a schedule", symbol: "clock", tint: SR.amber, on: true)
                    HStack {
                        Text(verbatim: "From").font(.subheadline).foregroundStyle(SR.textSecondary)
                        Spacer()
                        pill("21:00")
                        Text(verbatim: "to").font(.subheadline).foregroundStyle(SR.textSecondary)
                        pill("07:00")
                    }
                    toggle("Follow device timezone", symbol: "globe", tint: SR.sage, on: false)
                } header: {
                    Text(verbatim: "Display & time")
                } footer: {
                    Text(verbatim: "Times use Stockholm time.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(SR.bg)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Image(systemName: "chevron.left").font(.body.weight(.semibold))
                }
            }
        }
    }

    private func toggle(_ title: String, symbol: String, tint: Color, on: Bool, detail: String? = nil) -> some View {
        Toggle(isOn: .constant(on)) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(tint.opacity(0.16), in: .rect(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: title).font(.body).foregroundStyle(SR.textPrimary)
                    if let detail {
                        Text(verbatim: detail).font(.caption).foregroundStyle(SR.textSecondary)
                    }
                }
            }
        }
        .tint(SR.sage)
    }

    private func pill(_ text: String) -> some View {
        Text(verbatim: text).font(.body).monospacedDigit().foregroundStyle(SR.textPrimary)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.white.opacity(0.1), in: .rect(cornerRadius: 8))
    }
}

/// A synthetic Lock Screen backdrop: a dark wallpaper, the date and the big clock.
struct SRLockScreen<Content: View>: View {
    var time = "14:30"
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 0.12, green: 0.13, blue: 0.24), Color(red: 0.05, green: 0.05, blue: 0.09)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            VStack(spacing: 0) {
                Image(systemName: "lock.fill").font(.footnote).foregroundStyle(.white.opacity(0.8))
                Text(verbatim: "Saturday 6 December").font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85)).padding(.top, 8)
                Text(verbatim: time).font(.system(size: 84, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                content.padding(.top, 12)
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            Text(verbatim: "Preview").font(.caption2.weight(.heavy)).foregroundStyle(.white.opacity(0.6))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .overlay(Capsule().strokeBorder(.white.opacity(0.4)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 12)
        }
    }
}

/// A notification banner with its app icon, and its actions when expanded.
struct SRNotification: View {
    let title: String
    let message: String
    let time: String
    var actions: [String] = []

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "moon.zzz.fill").font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(SR.bg)
                    .frame(width: 38, height: 38)
                    .background(SR.sage, in: .rect(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 1) {
                    HStack {
                        Text(verbatim: title).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(verbatim: time).font(.caption).foregroundStyle(.white.opacity(0.6))
                    }
                    Text(verbatim: message).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.white)
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            HStack(spacing: 6) {
                ForEach(actions, id: \.self) { action in
                    Text(verbatim: action).font(.subheadline.weight(.medium)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .glassEffect(.regular, in: .rect(cornerRadius: 16))
                }
            }
        }
    }
}

struct SRLockReminders: View {
    var body: some View {
        SRLockScreen {
            VStack(spacing: 8) {
                SRNotification(
                    title: "Nap window soon", message: "Elsa's next nap window opens around 14:45.", time: "now",
                    actions: ["Start sleep", "Snooze 15m"])
                SRNotification(
                    title: "Bedtime wind-down",
                    message: "Bedtime is usually around 19:30–20:00. Time to dim the lights.",
                    time: "yesterday", actions: ["Start sleep", "Snooze 15m"])
                SRNotification(
                    title: "Vitamin D", message: "Elsa's daily vitamin D, when it suits you.", time: "09:00",
                    actions: ["Log Vitamin D"])
            }
        }
    }
}
