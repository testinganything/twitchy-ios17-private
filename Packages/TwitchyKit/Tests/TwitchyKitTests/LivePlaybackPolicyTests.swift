import Foundation
import Testing
@testable import TwitchyPlayback

private func sample(
    elapsed: Double,
    current: Double? = 100,
    end: Double? = 140,
    waiting: Bool = true,
    advancing: Bool = false,
    paused: Bool = false,
    live: Bool = true
) -> PlaybackHealthSample {
    PlaybackHealthSample(
        elapsed: elapsed, currentTime: current, seekableEnd: end, seekableStart: 0,
        isWaiting: waiting, isAdvancing: advancing, isPaused: paused, isLive: live
    )
}

@Test func liveDistanceMeasuresSeekableEndGap() {
    #expect(sample(elapsed: 0).liveDistance == 40)
    #expect(sample(elapsed: 0, current: nil).liveDistance == nil)
    #expect(sample(elapsed: 0, current: 200, end: 140).liveDistance == 0)
}

@Test func healthyPlaybackNeverActs() {
    var policy = LivePlaybackPolicy()
    for tick in 1...60 {
        let decision = policy.evaluate(sample(elapsed: Double(tick), waiting: false, advancing: true))
        #expect(decision == .none)
    }
    #expect(policy.stallEpisodeCount == 0)
    #expect(policy.seeksIssued == 0)
}

@Test func pausedPlaybackIsNotAStall() {
    var policy = LivePlaybackPolicy()
    for tick in 1...60 {
        #expect(policy.evaluate(sample(elapsed: Double(tick), paused: true)) == .none)
    }
    #expect(policy.totalStallDuration == 0)
}

@Test func shortStallNearLiveEdgeWaits() {
    var policy = LivePlaybackPolicy()
    // 10s behind the edge: within maxLiveDistance, so no seek; stall is
    // shorter than the failure threshold, so no reload either.
    for tick in 1...20 {
        #expect(policy.evaluate(sample(elapsed: Double(tick), current: 130, end: 140)) == .none)
    }
    #expect(policy.stallEpisodeCount == 1)
}

@Test func sustainedStallFarBehindSeeksToLiveEdge() {
    var policy = LivePlaybackPolicy()
    var decision = LiveRecoveryDecision.none
    for tick in 1...8 {
        decision = policy.evaluate(sample(elapsed: Double(tick))) // 40s behind
    }
    // Target is seekable end minus holdback.
    #expect(decision == .seekToLiveEdge(targetTime: 134))
    #expect(policy.seeksIssued == 1)
}

@Test func stallBeyondFailureThresholdReloads() {
    var policy = LivePlaybackPolicy()
    var decision = LiveRecoveryDecision.none
    // Near the edge, so no seek intervenes before the failure threshold.
    for tick in 1...25 {
        decision = policy.evaluate(sample(elapsed: Double(tick), current: 135, end: 140))
    }
    #expect(decision == .reload)
}

@Test func seeksAreBoundedByCooldownAndSessionCap() {
    var config = LivePlaybackConfiguration()
    config.maxSeeksPerSession = 2
    config.seekCooldown = 20
    var policy = LivePlaybackPolicy(configuration: config)
    var seeks = 0
    // Continuous stall far behind the edge for 200 simulated seconds.
    // (Failure threshold raised so seeks, not reload, are exercised.)
    policy = LivePlaybackPolicy(configuration: {
        var c = config; c.stallFailureThreshold = 10_000; return c
    }())
    for tick in 1...200 {
        if case .seekToLiveEdge = policy.evaluate(sample(elapsed: Double(tick))) { seeks += 1 }
    }
    #expect(seeks == 2)
    #expect(policy.seeksIssued == 2)
}

@Test func nonLiveContentNeverSeeks() {
    var policy = LivePlaybackPolicy(configuration: {
        var c = LivePlaybackConfiguration(); c.stallFailureThreshold = 10_000; return c
    }())
    for tick in 1...60 {
        #expect(policy.evaluate(sample(elapsed: Double(tick), live: false)) == .none)
    }
}

@Test func resumeSeekOnlyWhenFarBehind() {
    var policy = LivePlaybackPolicy()
    #expect(policy.resumeDecision(for: sample(elapsed: 100, current: 130, end: 140, paused: true)) == nil)
    #expect(policy.resumeDecision(for: sample(elapsed: 100, current: 80, end: 140, paused: true)) == 134)
}

@Test func stallMetricsAccumulateAcrossEpisodes() {
    var policy = LivePlaybackPolicy()
    for tick in 1...5 { _ = policy.evaluate(sample(elapsed: Double(tick), current: 135, end: 140)) }
    _ = policy.evaluate(sample(elapsed: 6, waiting: false, advancing: true))
    for tick in 7...9 { _ = policy.evaluate(sample(elapsed: Double(tick), current: 135, end: 140)) }
    #expect(policy.stallEpisodeCount == 2)
    #expect(policy.longestStallDuration == 5)
    #expect(policy.totalStallDuration == 8)
}

@Test func programDateLatencyIsRecordedButNotActedOnAlone() {
    var policy = LivePlaybackPolicy()
    var s = sample(elapsed: 1, waiting: false, advancing: true)
    s.programDateLatency = 42
    #expect(policy.evaluate(s) == .none)
    #expect(policy.lastProgramDateLatency == 42)
    #expect(policy.lastLiveDistance == 40)
}
