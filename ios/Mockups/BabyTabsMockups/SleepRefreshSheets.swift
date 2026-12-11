import SwiftUI

// Sleep Refresh captures 5–6: the upgraded running-sleep sheet and the new Log past sleep sheet
// (SWF-68, SWF-71 night flag), shaped like the shipping `RunningSleepView` (`LogViews.swift`).

/// Today with a sheet open over it, the way the app presents its log sheets.
struct SRSheetOver<Content: View>: View {
    var state = TodayState.awake
    var height: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        SRToday(state: state)
            .sheet(isPresented: .constant(true)) {
                content
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .presentationDetents([.height(height)])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(SR.bg)
                    .interactiveDismissDisabled()
            }
    }
}

struct SRSheetHeader: View {
    let title: String
    var subtitle: String?
    var symbol = "moon.zzz"
    var tint = SR.sleep

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.16), in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title).font(.headline).foregroundStyle(SR.textPrimary)
                if let subtitle {
                    Text(verbatim: subtitle).font(.subheadline.weight(.medium)).foregroundStyle(SR.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// The app's primary capsule button, in the sleep color.
struct SRPrimaryButton: View {
    let title: String
    var tint = SR.sleep

    var body: some View {
        Text(verbatim: title)
            .font(.body.weight(.semibold))
            .foregroundStyle(SR.bg)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(tint, in: .capsule)
    }
}

/// A grouped card of rows with dividers, like the Sleep plan's.
struct SRCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(SR.surfaceAlt, in: .rect(cornerRadius: 16))
    }
}

struct SRCardDivider: View {
    var body: some View { SR.divider.frame(height: 1).padding(.leading, 12) }
}

/// "Note" with its text, a placeholder when empty.
struct SRNoteRow: View {
    var text: String?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "note.text").font(.subheadline).foregroundStyle(SR.textSecondary).frame(width: 22)
            Text(verbatim: text ?? "Add a note").font(.subheadline)
                .foregroundStyle(text == nil ? SR.textTertiary : SR.textPrimary)
            Spacer(minLength: 0)
            Image(systemName: "pencil").font(.footnote).foregroundStyle(SR.textTertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }
}

/// "Night sleep": marks an ambiguous evening start as the night (SWF-71).
struct SRNightToggle: View {
    var isOn: Bool
    var detail = "Counts toward the night, not a nap"

    var body: some View {
        Toggle(isOn: .constant(isOn)) {
            HStack(spacing: 10) {
                Image(systemName: "moon.stars").font(.subheadline).foregroundStyle(SR.night).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: "Night sleep").font(.subheadline.weight(.semibold)).foregroundStyle(SR.textPrimary)
                    Text(verbatim: detail).font(.caption2).foregroundStyle(SR.textSecondary)
                }
            }
        }
        .tint(SR.sleep)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

/// Capture 5: the running nap's sheet, with quick backdating and the new fields.
struct SRRunningSleep: View {
    var body: some View {
        SRSheetOver(state: .asleep, height: 500) {
            VStack(spacing: 14) {
                SRSheetHeader(title: "Elsa is sleeping", subtitle: "Nap · started 14:12")
                Text(verbatim: "18 min")
                    .font(.largeTitle.weight(.bold)).monospacedDigit()
                    .foregroundStyle(SR.sleep)
                    .frame(maxWidth: .infinity)
                SRCard {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: "Started").font(.caption2).foregroundStyle(SR.textSecondary)
                            Text(verbatim: "14:12").font(.subheadline.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(SR.textPrimary)
                        }
                        Spacer(minLength: 4)
                        ForEach(["-5m", "-10m", "-15m"], id: \.self) { chip in
                            Text(verbatim: chip)
                                .font(.footnote.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(SR.sleep)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(SR.sleep.opacity(0.14), in: .capsule)
                        }
                        Image(systemName: "clock").font(.subheadline).foregroundStyle(SR.textSecondary)
                            .frame(width: 32, height: 30)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    SRCardDivider()
                    SRNoteRow(text: "Fell asleep in the pram")
                    SRCardDivider()
                    SRNightToggle(isOn: false)
                }
                HStack(spacing: 10) {
                    Image(systemName: "waveform").font(.subheadline).foregroundStyle(SR.textTertiary).frame(width: 22)
                    Text(verbatim: "White noise").font(.subheadline).foregroundStyle(SR.textTertiary)
                    Text(verbatim: "LATER")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(SR.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(Capsule().strokeBorder(SR.textTertiary.opacity(0.6)))
                    Spacer(minLength: 0)
                    Toggle(isOn: .constant(false)) { EmptyView() }.labelsHidden().disabled(true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .overlay(
                    RoundedRectangle(cornerRadius: 16).strokeBorder(
                        SR.textTertiary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                SRPrimaryButton(title: "Stop sleep")
            }
        }
    }
}

/// Capture 6: logging a sleep after the fact, from the Sleep button's long-press menu.
struct SRPastSleep: View {
    var body: some View {
        SRSheetOver(height: 470) {
            VStack(spacing: 14) {
                HStack {
                    SRSheetHeader(title: "Log past sleep", subtitle: "Elsa · today", symbol: "clock.arrow.circlepath")
                    Text(verbatim: "Cancel").font(.subheadline).foregroundStyle(SR.textTertiary)
                }
                SRCard {
                    timeRow("Fell asleep", "Today", "12:10")
                    SRCardDivider()
                    timeRow("Woke up", "Today", "12:40")
                }
                HStack(spacing: 8) {
                    Image(systemName: "moon.zzz.fill").font(.footnote)
                    Text(verbatim: "30 min").font(.subheadline.weight(.bold)).monospacedDigit()
                    Text(verbatim: "· a nap, 12:10–12:40").font(.subheadline).foregroundStyle(SR.textSecondary)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(SR.sleep)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(SR.sleep.opacity(0.12), in: .rect(cornerRadius: 14))
                SRCard {
                    SRNoteRow()
                    SRCardDivider()
                    SRNightToggle(isOn: false)
                }
                SRPrimaryButton(title: "Save sleep")
            }
        }
    }

    private func timeRow(_ label: String, _ day: String, _ time: String) -> some View {
        HStack {
            Text(verbatim: label).font(.subheadline).foregroundStyle(SR.textPrimary)
            Spacer()
            pill(day)
            pill(time)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    /// Drawn like a compact `DatePicker`.
    private func pill(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.body).monospacedDigit()
            .foregroundStyle(SR.textPrimary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.1), in: .rect(cornerRadius: 8))
    }
}
