import AVKit
import BabyTabsCore
import SwiftUI

/// The built-in sleep sounds (SWF-74): sound, timer, volume, output, stop-with-sleep and Play/Pause.
/// Reads `\.palette`, so Ultra-Dim reaches it like the sleep sheets.
struct SoundsSheet: View {
    @Environment(\.palette) private var palette
    let player: NoisePlayer
    let format: TodayFormat

    private var settings: NoiseSettings { player.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                SheetHeader(
                    image: Image(systemName: "waveform"), tint: palette.tint(.sleep), title: "Sounds",
                    subtitle: Text(
                        verbatim: format.soundsSubtitle(
                            playing: player.isPlaying, paused: player.status == .interrupted,
                            endDate: player.timer?.endDate)),
                    subtitleId: "soundsStatus")
                AudioRoutePicker(tint: palette.textSecondary, activeTint: palette.tint(.sleep))
                    .frame(width: 44, height: 44)
                    .accessibilityLabel(Text("Sound output"))
                    .accessibilityIdentifier("soundRoutePicker")
            }
            if player.isBlocked {
                MonitorNotice(
                    symbol: "mic", text: Text("Sounds are off while this iPhone is the baby station."),
                    id: "soundsBlocked")
            }
            HStack(spacing: 8) {
                ForEach(NoiseType.allCases, id: \.self) { type in soundTile(type) }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Timer").font(Theme.Fonts.rowTime.weight(.semibold)).foregroundStyle(palette.textSecondary)
                Picker("Timer", selection: Binding(get: { settings.timer }, set: { player.setTimer($0) })) {
                    ForEach(NoiseTimerOption.allCases, id: \.self) { option in
                        Text(verbatim: format.timerLabel(option)).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("soundTimer")
            }
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").foregroundStyle(palette.textSecondary).accessibilityHidden(true)
                Slider(value: Binding(get: { settings.volume }, set: { player.setVolume($0) }), in: 0...1) {
                    Text("Volume")
                }
                .tint(palette.tint(.sleep))
                .accessibilityIdentifier("soundVolume")
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
            Toggle(isOn: Binding(get: { settings.stopWithSleep }, set: { player.setStopWithSleep($0) })) {
                Text("Stop sound when sleep stops")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(palette.textPrimary)
            }
            .tint(palette.tint(.sleep))
            .accessibilityIdentifier("stopWithSleepToggle")
            HStack(spacing: 12) {
                SoundPlayButton(player: player, size: 60, id: "soundPlayButton")
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        verbatim: format.soundStatus(
                            settings.type, playing: player.isPlaying, timer: settings.timer,
                            remaining: player.remaining)
                    )
                    .font(Theme.Fonts.tileValue)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityIdentifier("soundPlayStatus")
                    Text("Generated on this iPhone, fades out over the last minute.")
                        .font(Theme.Fonts.note)
                        .foregroundStyle(palette.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if player.startFailed {
                Text("The sound couldn't start. Check that no other app is using audio, then try again.")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(palette.danger)
                    .accessibilityIdentifier("soundError")
            }
            Label {
                Text("Keep volume moderate (under 50 dB) and place your iPhone away from the crib.")
            } icon: {
                Image(systemName: "ear")
            }
            .font(Theme.Fonts.note)
            .foregroundStyle(palette.textSecondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("soundSafetyNote")
        }
        .disabled(player.isBlocked)
    }

    private func soundTile(_ type: NoiseType) -> some View {
        let selected = settings.type == type
        return Button {
            player.setType(type)
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "waveform").font(.title3)
                Text(verbatim: format.soundName(type))
                    .font(Theme.Fonts.rowTime.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? palette.bg : palette.tint(.sleep))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                selected ? palette.tint(.sleep) : palette.tint(.sleep).opacity(0.14),
                in: .rect(cornerRadius: Theme.Radius.card)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: format.noiseTitle(type)))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("sound-\(type.rawValue)")
    }
}

/// The running sleep sheet's compact Sounds row: the sound and its status open the Sounds sheet, the
/// trailing button plays or pauses in place.
struct SoundsRow: View {
    @Environment(\.palette) private var palette
    let player: NoisePlayer
    let format: TodayFormat
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform")
                        .font(Theme.Fonts.tileValue)
                        .foregroundStyle(palette.tint(.sleep))
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Sounds").font(Theme.Fonts.secondary.weight(.semibold))
                            .foregroundStyle(palette.textPrimary)
                        Group {
                            if player.isBlocked {
                                Text("Off while this iPhone is the baby station")
                            } else {
                                Text(
                                    verbatim: format.soundStatus(
                                        player.settings.type, playing: player.isPlaying, timer: player.settings.timer,
                                        remaining: player.remaining))
                            }
                        }
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(palette.textSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(Theme.Fonts.rowTime.weight(.semibold))
                        .foregroundStyle(palette.textTertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("soundsRow")
            SoundPlayButton(player: player, size: 36, id: "soundsRowPlayButton")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }
}

/// A circular Play/Pause in the sleep tint.
struct SoundPlayButton: View {
    @Environment(\.palette) private var palette
    let player: NoisePlayer
    let size: CGFloat
    let id: String

    var body: some View {
        Button {
            player.toggle()
        } label: {
            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                .font(size > 44 ? .title2 : .subheadline)
                .foregroundStyle(palette.bg)
                .frame(width: size, height: size)
                .background(palette.tint(.sleep), in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(player.isBlocked)
        .opacity(player.isBlocked ? 0.4 : 1)
        .accessibilityLabel(Text(player.isPlaying ? "Pause sound" : "Play sound"))
        .accessibilityValue(Text(player.isPlaying ? "Playing" : "Not playing"))
        .accessibilityIdentifier(id)
    }
}

/// AirPlay and Bluetooth output (`AVRoutePickerView`), tinted from the palette.
struct AudioRoutePicker: UIViewRepresentable {
    let tint: Color
    let activeTint: Color

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.tintColor = UIColor(tint)
        view.activeTintColor = UIColor(activeTint)
    }
}
