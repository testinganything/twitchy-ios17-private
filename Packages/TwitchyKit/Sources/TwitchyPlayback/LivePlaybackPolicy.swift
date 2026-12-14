import Foundation

/// Pure, testable live-playback health policy.
///
/// Design rules (Milestone 1, Xtra-parity programme):
/// - AVPlayer remains the sole A/V synchronisation authority. This policy
///   never adjusts playback rate and never touches audio/video rendering;
///   it only decides *whether* to wait, seek toward the live edge, or hand
///   over to the existing bounded reload/recovery path.
/// - Decisions are bounded: seeks have a cooldown and a per-session cap so
///   a pathological stream cannot cause a seek loop (which would itself
///   create freezes).
/// - All thresholds are configuration, not constants buried in the player,
///   so they can be tuned from device measurements later.
public struct LivePlaybackConfiguration: Sendable, Equatable {
    /// Distance behind the seekable-range end beyond which playback is
    /// considered to have fallen off the live edge.
    public var maxLiveDistance: Double
    /// How far behind the seekable end a live-edge seek lands. Landing
    /// exactly on the end starves the buffer; a small holdback is safer.
    public var liveEdgeHoldback: Double
    /// Continuous waiting time after which a far-behind stream is seeked
    /// to the live edge instead of waiting for a stale buffer to fill.
    public var stallSeekThreshold: Double
    /// Continuous waiting time after which playback is declared failed and
    /// the existing bounded recovery path takes over.
    public var stallFailureThreshold: Double
    /// Minimum seconds between policy-driven live-edge seeks.
    public var seekCooldown: Double
    /// Maximum policy-driven seeks per playback session.
    public var maxSeeksPerSession: Int
    /// On resume from a user pause, seek to the live edge when further
    /// behind than this. `nil` disables resume seeking (pause position is
    /// preserved, matching DVR-style behaviour).
    public var resumeSeekThreshold: Double?

    public init(
        maxLiveDistance: Double = 30,
        liveEdgeHoldback: Double = 6,
        stallSeekThreshold: Double = 8,
        stallFailureThreshold: Double = 25,
        seekCooldown: Double = 20,
        maxSeeksPerSession: Int = 6,
        resumeSeekThreshold: Double? = 45
    ) {
        self.maxLiveDistance = maxLiveDistance
        self.liveEdgeHoldback = liveEdgeHoldback
        self.stallSeekThreshold = stallSeekThreshold
        self.stallFailureThreshold = stallFailureThreshold
        self.seekCooldown = seekCooldown
        self.maxSeeksPerSession = maxSeeksPerSession
        self.resumeSeekThreshold = resumeSeekThreshold
    }

    public static let `default` = LivePlaybackConfiguration()
}

/// One observation of player health, sampled by the controller's watchdog.
/// Pure value type so the policy can be unit-tested without AVFoundation.
public struct PlaybackHealthSample: Sendable, Equatable {
    /// Seconds since the policy/session started (monotonic).
    public var elapsed: Double
    /// Current playhead position in seconds, if known and finite.
    public var currentTime: Double?
    /// End of the seekable range in seconds (live edge), if known.
    public var seekableEnd: Double?
    /// Start of the seekable range in seconds, if known.
    public var seekableStart: Double?
    /// Wall-clock latency derived from program-date-time
    /// (`AVPlayerItem.currentDate()` vs now), if available. This is an
    /// estimate: it inherits any clock skew and playlist PDT fabrication.
    public var programDateLatency: Double?
    /// Player is waiting to play at the specified rate (buffering).
    public var isWaiting: Bool
    /// Playhead advanced since the previous sample.
    public var isAdvancing: Bool
    /// User has paused playback.
    public var isPaused: Bool
    /// Content is a live stream (policy seeks only apply to live).
    public var isLive: Bool

    public init(
        elapsed: Double,
        currentTime: Double? = nil,
        seekableEnd: Double? = nil,
        seekableStart: Double? = nil,
        programDateLatency: Double? = nil,
        isWaiting: Bool = false,
        isAdvancing: Bool = false,
        isPaused: Bool = false,
        isLive: Bool = true
    ) {
        self.elapsed = elapsed
        self.currentTime = currentTime
        self.seekableEnd = seekableEnd
        self.seekableStart = seekableStart
        self.programDateLatency = programDateLatency
        self.isWaiting = isWaiting
        self.isAdvancing = isAdvancing
        self.isPaused = isPaused
        self.isLive = isLive
    }

    /// Seconds behind the seekable-range end, when both values are known.
    /// This measures distance from the newest media the player knows
    /// about, which is a lower bound on true broadcast latency.
    public var liveDistance: Double? {
        guard let currentTime, let seekableEnd,
              currentTime.isFinite, seekableEnd.isFinite else { return nil }
        return max(0, seekableEnd - currentTime)
    }

    /// A sample counts as stalled when playback should be progressing but
    /// is not: waiting for data, or not advancing while unpaused.
    public var isStalled: Bool {
        !isPaused && (isWaiting || !isAdvancing)
    }
}

public enum LiveRecoveryDecision: Sendable, Equatable {
    /// Healthy, or not enough evidence to act. Keep waiting/playing.
    case none
    /// Seek to this absolute time (seconds) to rejoin the live edge.
    case seekToLiveEdge(targetTime: Double)
    /// Stall exceeded the failure threshold: declare failure and let the
    /// existing bounded source-recovery path reload.
    case reload
}

/// Stateful stall/live-edge tracker. Feed it one sample per watchdog tick
/// (nominally 1s); it returns a bounded recovery decision.
public struct LivePlaybackPolicy: Sendable {
    public let configuration: LivePlaybackConfiguration
    /// Continuous stalled seconds in the current stall episode.
    public private(set) var currentStallDuration: Double = 0
    /// Number of distinct stall episodes observed.
    public private(set) var stallEpisodeCount: Int = 0
    /// Total stalled seconds across the session.
    public private(set) var totalStallDuration: Double = 0
    /// Longest single stall episode, seconds.
    public private(set) var longestStallDuration: Double = 0
    /// Policy-driven seeks issued this session.
    public private(set) var seeksIssued: Int = 0
    /// Most recent live-distance measurement, if any.
    public private(set) var lastLiveDistance: Double?
    /// Most recent program-date-time latency estimate, if any.
    public private(set) var lastProgramDateLatency: Double?

    private var lastSampleElapsed: Double?
    private var lastSeekElapsed: Double?
    private var wasStalled = false

    public init(configuration: LivePlaybackConfiguration = .default) {
        self.configuration = configuration
    }

    public mutating func reset() {
        self = LivePlaybackPolicy(configuration: configuration)
    }

    /// Process one health sample and return the recovery decision.
    public mutating func evaluate(_ sample: PlaybackHealthSample) -> LiveRecoveryDecision {
        let tick = lastSampleElapsed.map { max(0, sample.elapsed - $0) } ?? 0
        lastSampleElapsed = sample.elapsed
        if let distance = sample.liveDistance { lastLiveDistance = distance }
        if let latency = sample.programDateLatency, latency.isFinite, latency >= 0 {
            lastProgramDateLatency = latency
        }

        guard sample.isStalled else {
            if wasStalled {
                longestStallDuration = max(longestStallDuration, currentStallDuration)
            }
            wasStalled = false
            currentStallDuration = 0
            return .none
        }

        if !wasStalled { stallEpisodeCount += 1 }
        wasStalled = true
        // First stalled tick has no predecessor interval; count it as one
        // nominal tick so thresholds behave like the previous 1s watchdog.
        let increment = tick > 0 ? tick : 1
        currentStallDuration += increment
        totalStallDuration += increment
        longestStallDuration = max(longestStallDuration, currentStallDuration)

        if currentStallDuration >= configuration.stallFailureThreshold {
            return .reload
        }

        // A stalled player that has fallen far behind the live edge is
        // usually waiting on media that no longer matters. Seeking to the
        // edge (bounded, with cooldown) recovers faster than reloading.
        if sample.isLive,
           currentStallDuration >= configuration.stallSeekThreshold,
           let distance = sample.liveDistance,
           distance > configuration.maxLiveDistance,
           let target = liveEdgeTarget(for: sample),
           canSeek(at: sample.elapsed) {
            seeksIssued += 1
            lastSeekElapsed = sample.elapsed
            currentStallDuration = 0
            wasStalled = false
            return .seekToLiveEdge(targetTime: target)
        }
        return .none
    }

    /// Decision when the user resumes from pause. Returns a seek target
    /// only when configured and the playhead has fallen far behind;
    /// otherwise `nil` (resume where paused).
    public mutating func resumeDecision(for sample: PlaybackHealthSample) -> Double? {
        guard sample.isLive,
              let threshold = configuration.resumeSeekThreshold,
              let distance = sample.liveDistance,
              distance > threshold,
              let target = liveEdgeTarget(for: sample),
              canSeek(at: sample.elapsed) else { return nil }
        seeksIssued += 1
        lastSeekElapsed = sample.elapsed
        return target
    }

    /// Absolute seek target near the live edge, clamped inside the
    /// seekable range. `nil` when the range is unknown or too small.
    public func liveEdgeTarget(for sample: PlaybackHealthSample) -> Double? {
        guard let end = sample.seekableEnd, end.isFinite else { return nil }
        var target = end - configuration.liveEdgeHoldback
        if let start = sample.seekableStart, start.isFinite {
            target = max(target, start)
        }
        if let current = sample.currentTime, current.isFinite, target <= current {
            return nil
        }
        return target
    }

    private func canSeek(at elapsed: Double) -> Bool {
        guard seeksIssued < configuration.maxSeeksPerSession else { return false }
        if let lastSeekElapsed, elapsed - lastSeekElapsed < configuration.seekCooldown {
            return false
        }
        return true
    }
}
