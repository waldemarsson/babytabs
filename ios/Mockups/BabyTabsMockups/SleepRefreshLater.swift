import SwiftUI

// Sleep Refresh captures 14–16: the backlog surfaces (SWF-73 Live Activity, Dynamic Island and
// Watch Smart Stack; SWF-75 widgets; SWF-74 noise player), drawn as SwiftUI at their system size
// classes so the later builds share the same look. No widget or ActivityKit targets.

/// A dark board with labelled previews.
private struct Board<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.12, green: 0.13, blue: 0.24), Color(red: 0.04, green: 0.04, blue: 0.07)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct Caption: View {
    let text: String

    var body: some View {
        Text(verbatim: text.uppercased()).font(.caption2.weight(.bold)).tracking(0.6)
            .foregroundStyle(.white.opacity(0.55))
            .padding(.top, 6)
    }
}

private let sleepIcon = Image(systemName: "moon.zzz.fill")

/// The running nap's progress toward its expected wake window (14:12 → 14:55–15:10).
private struct WakeProgress: View {
    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    // The expected wake window, as a lighter band.
                    Capsule().fill(SR.sleep.opacity(0.35))
                        .frame(width: proxy.size.width * 15 / 58)
                        .offset(x: proxy.size.width * 43 / 58)
                    Capsule().fill(SR.sleep).frame(width: proxy.size.width * 18 / 58)
                }
            }
            .frame(height: 6)
            HStack {
                Text(verbatim: "14:12")
                Spacer()
                Text(verbatim: "wake 14:55–15:10")
            }
            .font(.caption2).monospacedDigit().foregroundStyle(.white.opacity(0.6))
        }
    }
}

struct SRLaterLive: View {
    var body: some View {
        Board {
            Caption(text: "Lock Screen · Live Activity")
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    sleepIcon.font(.system(size: 18, weight: .semibold)).foregroundStyle(SR.sleep)
                        .frame(width: 38, height: 38).background(SR.sleep.opacity(0.18), in: .circle)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: "Elsa is sleeping").font(.subheadline.weight(.semibold))
                        Text(verbatim: "Nap 3 · since 14:12").font(.caption).foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                    Text(verbatim: "18:04").font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(SR.sleep)
                }
                WakeProgress()
                HStack(spacing: 8) {
                    button("Stop sleep", filled: true)
                    button("Today: \(dur(SRDay.nightMinutes + SRDay.napMinutes + 18)) so far", filled: false)
                }
            }
            .foregroundStyle(.white)
            .padding(14)
            .background(.black.opacity(0.55), in: .rect(cornerRadius: 24))

            Caption(text: "Dynamic Island · compact and minimal")
            HStack(spacing: 14) {
                HStack {
                    sleepIcon.foregroundStyle(SR.sleep)
                    Spacer()
                    Text(verbatim: "18m").monospacedDigit().foregroundStyle(SR.sleep)
                }
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 14)
                .frame(width: 200, height: 37)
                .background(.black, in: .capsule)
                sleepIcon.font(.system(size: 13, weight: .semibold)).foregroundStyle(SR.sleep)
                    .frame(width: 37, height: 37).background(.black, in: .circle)
            }
            .frame(maxWidth: .infinity)

            Caption(text: "Dynamic Island · expanded")
            VStack(spacing: 10) {
                HStack {
                    Label {
                        Text(verbatim: "Elsa · nap")
                    } icon: {
                        sleepIcon.foregroundStyle(SR.sleep)
                    }
                    .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(verbatim: "18:04").font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(SR.sleep)
                }
                WakeProgress()
                button("Stop sleep", filled: true)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .background(.black, in: .rect(cornerRadius: 44))

            Caption(text: "Apple Watch · Smart Stack (.small)")
            HStack(spacing: 18) {
                watch
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Same running nap on the wrist; tap opens the stop action.")
                        .font(.caption).foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func button(_ title: String, filled: Bool) -> some View {
        Text(verbatim: title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(filled ? SR.bg : .white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(filled ? SR.sleep : .white.opacity(0.14), in: .capsule)
    }

    /// A 46 mm face with one small Smart Stack tile.
    private var watch: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: "Sat 6").font(.system(size: 13, weight: .semibold)).foregroundStyle(SR.sleep)
                Spacer()
                Text(verbatim: "14:30").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            }
            HStack(spacing: 8) {
                ZStack {
                    Circle().stroke(.white.opacity(0.2), lineWidth: 4)
                    Circle().trim(from: 0, to: 0.31).stroke(SR.sleep, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    sleepIcon.font(.system(size: 13)).foregroundStyle(SR.sleep)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "Asleep").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Text(verbatim: "18 min").font(.system(size: 17, weight: .bold)).monospacedDigit()
                        .foregroundStyle(SR.sleep)
                    Text(verbatim: "wake ~15:00").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.16), in: .rect(cornerRadius: 16))
        }
        .padding(12)
        .frame(width: 170, height: 150)
        .background(.black, in: .rect(cornerRadius: 40))
        .overlay(RoundedRectangle(cornerRadius: 40).strokeBorder(Color(white: 0.3), lineWidth: 5))
    }
}

struct SRLaterWidgets: View {
    var body: some View {
        Board {
            Caption(text: "Home Screen · small and medium")
            HStack(alignment: .top, spacing: 14) {
                small
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: "Tap the widget to open Today; the buttons log without opening the app.")
                        .font(.caption).foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            medium
            Caption(text: "Lock Screen · accessory")
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(.white.opacity(0.12))
                    Circle().trim(from: 0, to: 0.88).stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(5)
                    VStack(spacing: 0) {
                        sleepIcon.font(.system(size: 12))
                        Text(verbatim: "15m").font(.system(size: 13, weight: .bold)).monospacedDigit()
                    }
                }
                .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 1) {
                    Label {
                        Text(verbatim: "Next nap")
                    } icon: {
                        sleepIcon
                    }
                    .font(.system(size: 13, weight: .semibold))
                    Text(verbatim: "14:45–15:15").font(.system(size: 17, weight: .bold)).monospacedDigit()
                    Text(verbatim: "Awake 1h 50m").font(.system(size: 13))
                }
                .padding(.horizontal, 10)
                .frame(width: 170, height: 72, alignment: .leading)
                .background(.white.opacity(0.12), in: .rect(cornerRadius: 14))
            }
            .foregroundStyle(.white)
            Caption(text: "StandBy")
            standBy
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: "Elsa").font(.subheadline.weight(.bold)).foregroundStyle(SR.textPrimary)
                Spacer()
                sleepIcon.font(.footnote).foregroundStyle(SR.sleep)
            }
            Spacer(minLength: 0)
            Text(verbatim: "Awake 1h 50m").font(.caption).foregroundStyle(SR.textSecondary)
            Text(verbatim: "Nap 14:45").font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(SR.sleep)
            Capsule().fill(SR.sleep.opacity(0.25)).frame(height: 4)
                .overlay(alignment: .leading) { Capsule().fill(SR.sleep).frame(width: 110, height: 4) }
            Text(verbatim: "Today \(dur(SRDay.nightMinutes + SRDay.napMinutes))").font(.caption2)
                .foregroundStyle(SR.textSecondary)
        }
        .padding(14)
        .frame(width: 158, height: 158)
        .background(SR.surface, in: .rect(cornerRadius: 24))
    }

    private var medium: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: "Elsa · awake 1h 50m").font(.footnote.weight(.semibold)).foregroundStyle(SR.textPrimary)
                Text(verbatim: "Next nap 14:45–15:15").font(.subheadline.weight(.bold)).monospacedDigit()
                    .foregroundStyle(SR.sleep)
                Spacer(minLength: 0)
                row(.bottle, "Bottle 120 ml · 1h ago")
                row(.diaper, "Small Pee · 45m ago")
                row(.vitaminD, "Vitamin D given 09:10")
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                widgetButton("Sleep", kind: .sleep)
                widgetButton("Diaper", kind: .diaper)
            }
        }
        .padding(14)
        .frame(height: 158)
        .frame(maxWidth: .infinity)
        .background(SR.surface, in: .rect(cornerRadius: 24))
    }

    private func row(_ kind: Sample.Kind, _ text: String) -> some View {
        HStack(spacing: 6) {
            SRKindIcon(kind: kind, size: 10).foregroundStyle(kind.srTint).frame(width: 14)
            Text(verbatim: text).font(.caption2).foregroundStyle(SR.textSecondary)
        }
    }

    private func widgetButton(_ title: String, kind: Sample.Kind) -> some View {
        HStack(spacing: 6) {
            SRKindIcon(kind: kind, size: 13)
            Text(verbatim: title).font(.footnote.weight(.semibold))
        }
        .foregroundStyle(SR.bg)
        .frame(width: 104, height: 50)
        .background(kind.srTint, in: .rect(cornerRadius: 16))
    }

    /// Landscape on the charger: the big clock and the sleep widget, dimmed for night.
    private var standBy: some View {
        HStack(spacing: 10) {
            Text(verbatim: "14:30").font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(white: 0.1), in: .rect(cornerRadius: 20))
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(verbatim: "Elsa")
                } icon: {
                    sleepIcon
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(SR.sleep)
                Text(verbatim: "Next nap").font(.caption).foregroundStyle(.white.opacity(0.6))
                Text(verbatim: "14:45").font(.title.weight(.bold)).monospacedDigit().foregroundStyle(.white)
                Text(verbatim: "Start sleep").font(.footnote.weight(.semibold)).foregroundStyle(SR.bg)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(SR.sleep, in: .capsule)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Color(white: 0.1), in: .rect(cornerRadius: 20))
        }
        .padding(10)
        .frame(height: 176)
        .background(.black, in: .rect(cornerRadius: 28))
    }
}

/// Capture 16: the procedural noise player (SWF-74), from the running sleep sheet's sound row.
struct SRLaterNoise: View {
    var body: some View {
        SRSheetOver(state: .asleep, height: 450) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SRSheetHeader(title: "Sounds", subtitle: "Playing · stops at 15:12", symbol: "waveform")
                    Text(verbatim: "LATER")
                        .font(.caption2.weight(.heavy)).foregroundStyle(SR.textSecondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .overlay(Capsule().strokeBorder(SR.textTertiary.opacity(0.6)))
                }
                HStack(spacing: 8) {
                    sound("White", selected: false)
                    sound("Pink", selected: false)
                    sound("Brown", selected: true)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: "Timer").font(.footnote.weight(.semibold)).foregroundStyle(SR.textSecondary)
                    Picker(selection: .constant(45)) {
                        Text(verbatim: "15 min").tag(15)
                        Text(verbatim: "30 min").tag(30)
                        Text(verbatim: "45 min").tag(45)
                        Text(verbatim: "Until wake").tag(0)
                    } label: {
                        EmptyView()
                    }
                    .pickerStyle(.segmented)
                }
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill").foregroundStyle(SR.textSecondary)
                    Slider(value: .constant(0.4)).tint(SR.sleep)
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(SR.textSecondary)
                }
                HStack(spacing: 12) {
                    Image(systemName: "pause.fill").font(.title2).foregroundStyle(SR.bg)
                        .frame(width: 60, height: 60).background(SR.sleep, in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "Brown noise · 42 min left").font(.subheadline.weight(.semibold))
                            .foregroundStyle(SR.textPrimary)
                        Text(verbatim: "Generated on this iPhone, fades out over the last minute.")
                            .font(.caption).foregroundStyle(SR.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func sound(_ name: String, selected: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "waveform").font(.title3)
            Text(verbatim: name).font(.footnote.weight(.semibold))
        }
        .foregroundStyle(selected ? SR.bg : SR.sleep)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(selected ? SR.sleep : SR.sleep.opacity(0.14), in: .rect(cornerRadius: 16))
    }
}
