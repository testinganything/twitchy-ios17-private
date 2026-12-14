import Foundation

/// M4 player-control logic, kept free of AVFoundation so it is unit-testable.
/// AVPlayer remains the A/V-sync authority; these types only decide values
/// the controller applies (rate, volume, timer deadlines, visibility).
public enum PlaybackSpeed {
    public static let options: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    /// Snap any persisted value to the nearest supported speed.
    public static func normalized(_ value: Double) -> Double {
        guard value.isFinite, value > 0 else { return 1.0 }
        return options.min { abs($0 - value) < abs($1 - value) } ?? 1.0
    }
    public static func label(_ value: Double) -> String {
        let speed = normalized(value)
        return speed == 1.0 ? "1×" : String(format: "%g×", speed)
    }
}

public enum SleepTimerOption: String, CaseIterable, Sendable {
    case off, minutes15, minutes30, minutes45, minutes60, endOfMedia
    public var minutes: Int? {
        switch self {
        case .off, .endOfMedia: nil
        case .minutes15: 15
        case .minutes30: 30
        case .minutes45: 45
        case .minutes60: 60
        }
    }
    public var label: String {
        switch self {
        case .off: "Off"
        case .endOfMedia: "End of video"
        default: "\(minutes ?? 0) min"
        }
    }
}

/// Deadline-based sleep timer state. The controller owns the Task that
/// sleeps until `deadline`; this value decides firing/remaining so the
/// behaviour is testable without real time.
public struct SleepTimerState: Equatable, Sendable {
    public private(set) var option: SleepTimerOption = .off
    public private(set) var deadline: Date?
    public init() {}
    public var isActive: Bool { option != .off }
    public mutating func start(_ option: SleepTimerOption, now: Date = .now) {
        self.option = option
        deadline = option.minutes.map { now.addingTimeInterval(Double($0) * 60) }
    }
    public mutating func cancel() { option = .off; deadline = nil }
    public func remaining(now: Date = .now) -> TimeInterval? {
        deadline.map { max(0, $0.timeIntervalSince(now)) }
    }
    public func shouldFire(now: Date = .now) -> Bool {
        guard let deadline else { return false }
        return now >= deadline
    }
    /// End-of-media fires from the item-end notification, not the clock.
    public var firesAtMediaEnd: Bool { option == .endOfMedia }
    public func countdownLabel(now: Date = .now) -> String? {
        if firesAtMediaEnd { return "Sleep at end" }
        guard let remaining = remaining(now: now) else { return nil }
        let total = Int(remaining.rounded())
        return String(format: "Sleep %d:%02d", total / 60, total % 60)
    }
}

/// Secondary player buttons the user can show/hide (M4 customisation).
public enum PlayerButtonID: String, CaseIterable, Sendable {
    case speed, sleepTimer, audioOnly, pictureInPicture, quality, aspect, chatOverlay, diagnostics
    public var label: String {
        switch self {
        case .speed: "Playback speed"
        case .sleepTimer: "Sleep timer"
        case .audioOnly: "Audio only"
        case .pictureInPicture: "Picture in Picture"
        case .quality: "Quality"
        case .aspect: "Fill / fit"
        case .chatOverlay: "Chat overlay"
        case .diagnostics: "Diagnostics"
        }
    }
}
public enum PlayerButtonVisibility {
    public static func isVisible(_ button: PlayerButtonID, hidden: [String]) -> Bool {
        !hidden.contains(button.rawValue)
    }
    public static func toggling(_ button: PlayerButtonID, hidden: [String]) -> [String] {
        hidden.contains(button.rawValue) ? hidden.filter { $0 != button.rawValue } : hidden + [button.rawValue]
    }
}

/// Human-readable M1-metric formatting for the diagnostics view.
public enum DiagnosticsFormatter {
    public static func seconds(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.1f s", value)
    }
    public static func liveDistanceLabel(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "LIVE" }
        if value < 3 { return "LIVE" }
        return String(format: "LIVE −%.0f s", value)
    }
    public static func rows(state: String, liveDistance: Double?, latency: Double?,
                            stalls: Int, source: String?, quality: String) -> [(String, String)] {
        [("State", state),
         ("Live distance", seconds(liveDistance)),
         ("Estimated latency", seconds(latency)),
         ("Stall episodes", "\(stalls)"),
         ("Source", source ?? "—"),
         ("Quality", quality)]
    }
}
