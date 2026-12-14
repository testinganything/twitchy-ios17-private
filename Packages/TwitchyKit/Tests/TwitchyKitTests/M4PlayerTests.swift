import Testing
import Foundation
@testable import TwitchyCore
@testable import TwitchyPlayback

struct M4PlayerTests {
    @Test func speedNormalizesAndLabels() {
        #expect(PlaybackSpeed.normalized(1.1) == 1.0)
        #expect(PlaybackSpeed.normalized(1.4) == 1.5)
        #expect(PlaybackSpeed.normalized(0) == 1.0)
        #expect(PlaybackSpeed.normalized(.nan) == 1.0)
        #expect(PlaybackSpeed.label(1) == "1×")
        #expect(PlaybackSpeed.label(1.5) == "1.5×")
    }
    @Test func sleepTimerDeadlineLogic() {
        var timer = SleepTimerState()
        let start = Date(timeIntervalSince1970: 1_000_000)
        timer.start(.minutes15, now: start)
        #expect(timer.isActive)
        #expect(timer.remaining(now: start.addingTimeInterval(60)) == 14 * 60)
        #expect(!timer.shouldFire(now: start.addingTimeInterval(899)))
        #expect(timer.shouldFire(now: start.addingTimeInterval(900)))
        #expect(timer.countdownLabel(now: start) == "Sleep 15:00")
        timer.cancel()
        #expect(!timer.isActive)
        #expect(timer.remaining(now: start) == nil)
    }
    @Test func sleepEndOfMediaHasNoDeadline() {
        var timer = SleepTimerState()
        timer.start(.endOfMedia)
        #expect(timer.firesAtMediaEnd)
        #expect(timer.deadline == nil)
        #expect(!timer.shouldFire(now: .distantFuture))
        #expect(timer.countdownLabel() == "Sleep at end")
    }
    @Test func buttonVisibilityPrefs() {
        #expect(PlayerButtonVisibility.isVisible(.speed, hidden: []))
        let hidden = PlayerButtonVisibility.toggling(.speed, hidden: [])
        #expect(!PlayerButtonVisibility.isVisible(.speed, hidden: hidden))
        #expect(PlayerButtonVisibility.toggling(.speed, hidden: hidden).isEmpty)
    }
    @Test func diagnosticsFormatting() {
        #expect(DiagnosticsFormatter.seconds(nil) == "—")
        #expect(DiagnosticsFormatter.seconds(4.26) == "4.3 s")
        #expect(DiagnosticsFormatter.liveDistanceLabel(1) == "LIVE")
        #expect(DiagnosticsFormatter.liveDistanceLabel(12.4) == "LIVE −12 s")
        let rows = DiagnosticsFormatter.rows(state: "playing", liveDistance: 5, latency: nil,
                                             stalls: 2, source: "Proxy", quality: "720p")
        #expect(rows.count == 6)
        #expect(rows[3].1 == "2")
    }
    @Test func preferencesDecodeOldJSONWithM4Defaults() throws {
        let old = #"{"darkTheme":false,"preferredQuality":"720p"}"#
        let prefs = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
        #expect(prefs.playbackSpeed == 1)
        #expect(prefs.backgroundAudio)
        #expect(!prefs.chatOverlay)
        #expect(prefs.hiddenPlayerButtons.isEmpty)
        let roundTrip = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
        #expect(roundTrip == prefs)
    }
    @Test func preferencesClampSpeedAndVolume() throws {
        let json = #"{"playbackSpeed":9,"playerVolume":-2}"#
        let prefs = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        #expect(prefs.playbackSpeed == 2)
        #expect(prefs.playerVolume == 0)
    }
}
