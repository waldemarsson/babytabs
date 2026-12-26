import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

/// Room's and the Sounds row's copy (SWF-74, SWF-175), in both languages.
@Suite struct SoundsFormatTests {
    private let en = TodayFormat(language: "en")
    private let sv = TodayFormat(language: "sv")

    @Test func soundNamesAndTimers() {
        #expect(NoiseType.allCases.map(en.soundName) == ["White", "Pink", "Brown"])
        #expect(NoiseType.allCases.map(sv.soundName) == ["Vitt", "Rosa", "Brunt"])
        #expect(NoiseTimerOption.allCases.map(en.timerLabel) == ["15 min", "30 min", "60 min", "No timer"])
        #expect(NoiseTimerOption.allCases.map(sv.timerLabel) == ["15 min", "30 min", "60 min", "Ingen timer"])
    }

    @Test func statuses() {
        let statuses: [(NoisePlayer.Status, Int?, String, String)] = [
            (.playing, 24 * 60, "Brown noise, 24 min left", "Brunt brus, 24 min kvar"),
            (.playing, 23 * 60 + 1, "Brown noise, 24 min left", "Brunt brus, 24 min kvar"),
            (.playing, 60 * 60, "Brown noise, 60 min left", "Brunt brus, 60 min kvar"),
            (.playing, 61, "Brown noise, 2 min left", "Brunt brus, 2 min kvar"),
            (.playing, 60, "Brown noise, fading out", "Brunt brus, tonas ut"),
            (.playing, 1, "Brown noise, fading out", "Brunt brus, tonas ut"),
            (.playing, nil, "Brown noise, until you stop it", "Brunt brus, tills du stoppar det"),
            (.interrupted, 24 * 60, "Brown noise, paused", "Brunt brus, pausat"),
            (.stopped, nil, "Brown noise, not playing", "Brunt brus, spelar inte"),
        ]
        for (status, remaining, english, swedish) in statuses {
            #expect(en.soundStatus(.brown, status: status, remaining: remaining) == english)
            #expect(sv.soundStatus(.brown, status: status, remaining: remaining) == swedish)
        }
        #expect(sv.soundStatus(.pink, status: .stopped, remaining: nil) == "Rosa brus, spelar inte")
    }
}

/// The Room button (SWF-175): label, lit and dot.
@Suite struct RoomStatusTests {
    private let en = TodayFormat(language: "en")
    private let sv = TodayFormat(language: "sv")

    private func status(
        playing: Bool = false, remaining: Int? = nil, _ condition: MonitorCondition? = nil,
        station: RoomStatus.StationState? = nil
    ) -> RoomStatus {
        RoomStatus(isPlaying: playing, remaining: remaining, condition: condition, station: station)
    }

    @Test func labelIsTheTimeLeftOfAPlayingSoundElseRoom() {
        #expect(en.roomLabel(status()) == "Room" && sv.roomLabel(status()) == "Rum")
        #expect(en.roomLabel(status(playing: true)) == "Room", "no timer")
        #expect(en.roomLabel(status(playing: true, remaining: 23 * 60 + 30)) == "24 min")
        #expect(sv.roomLabel(status(playing: true, remaining: 20, .quiet)) == "1 min")
        #expect(en.roomLabel(status(remaining: 24 * 60)) == "Room", "a sound that isn't playing")
    }

    @Test func litWhileASoundPlaysOrTheMonitorRuns() {
        #expect(!status().isLit)
        #expect(status(playing: true).isLit)
        #expect(status(station: .fine).isLit && status(station: .notHeard).isLit)
        for condition in [
            MonitorCondition.connecting, .quiet, .live, .listeningNow, .reconnecting, .lost(since: .now), .paused,
        ] {
            #expect(status(condition).isLit, "\(condition)")
        }
        #expect(!status(.ended(.stopped)).isLit, "an ended session no longer runs")
        #expect(status(playing: true, .ended(.stopped)).isLit)
    }

    @Test func theDotIsForTroubleOnly() {
        for condition in [MonitorCondition.connecting, .quiet, .live, .listeningNow] {
            #expect(status(playing: true, condition).trouble == nil, "\(condition)")
        }
        #expect(status(.reconnecting).trouble == .reconnecting)
        for condition in [MonitorCondition.lost(since: .now), .paused, .microphonePaused, .ended(.stopped)] {
            #expect(status(condition).trouble == .notHeard, "\(condition)")
        }
        #expect(status().trouble == nil && status(playing: true, remaining: 60).trouble == nil)
        #expect(status(station: .fine).trouble == nil && status(station: .notHeard).trouble == .notHeard)
    }
}
