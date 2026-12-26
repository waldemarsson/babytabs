import AVKit
import BabyTabsCore
import SwiftUI

/// The built-in sleep sounds (SWF-74) on the Room sheet: status, speaker and Play/Pause, sound, timer, volume
/// and stop-with-sleep. Off, and saying why, while this iPhone is the baby station.
struct SoundsCard: View {
    @Environment(\.palette) private var palette
    let player: NoisePlayer
    let format: TodayFormat

    private var settings: NoiseSettings { player.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Sounds").font(Theme.Fonts.tileValue).foregroundStyle(palette.textPrimary)
                    SoundStatusText(player: player, format: format)
                        .font(Theme.Fonts.rowTime)
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("soundPlayStatus")
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                AudioRoutePicker(tint: palette.textSecondary, activeTint: palette.tint(.sleep))
                    .frame(width: 44, height: 44)
                    .accessibilityLabel(Text("Sound output"))
                    .accessibilityIdentifier("soundRoutePicker")
                SoundPlayButton(player: player, size: 44, id: "soundPlayButton")
            }
            Picker("Sounds", selection: Binding(get: { settings.type }, set: { player.setType($0) })) {
                ForEach(NoiseType.allCases, id: \.self) { Text(verbatim: format.soundName($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("soundType")
            Picker("Timer", selection: Binding(get: { settings.timer }, set: { player.setTimer($0) })) {
                ForEach(NoiseTimerOption.allCases, id: \.self) { Text(verbatim: format.timerLabel($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("soundTimer")
            HStack(spacing: 14) {
                Text("Volume").accessibilityHidden(true)
                Slider(value: Binding(get: { settings.volume }, set: { player.setVolume($0) }), in: 0...1) {
                    Text("Volume")
                }
                .tint(palette.tint(.sleep))
                .accessibilityIdentifier("soundVolume")
            }
            Toggle(isOn: Binding(get: { settings.stopWithSleep }, set: { player.setStopWithSleep($0) })) {
                Text("Stop when sleep stops")
            }
            .tint(palette.tint(.sleep))
            .accessibilityIdentifier("stopWithSleepToggle")
            if player.startFailed {
                Text("The sound couldn't start. Check that no other app is using audio, then try again.")
                    .foregroundStyle(palette.danger)
                    .accessibilityIdentifier("soundError")
            }
        }
        .font(Theme.Fonts.secondary)
        .foregroundStyle(palette.textPrimary)
        .padding(14)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
        .disabled(player.isBlocked)
    }
}

/// What the sound is doing, or why it can't play.
private struct SoundStatusText: View {
    let player: NoisePlayer
    let format: TodayFormat

    var body: some View {
        if player.isBlocked {
            Text("Off while this iPhone is listening in the room")
        } else {
            Text(
                verbatim: format.soundStatus(
                    player.settings.type, status: player.status, remaining: player.remaining))
        }
    }
}

/// The running sleep sheet's compact Sounds row: the sound and its status open Room, the trailing button plays or pauses in place.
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
                        SoundStatusText(player: player, format: format)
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
                .font(size > 40 ? .body : .subheadline)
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
