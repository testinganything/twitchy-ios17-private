import Foundation

/// Pure download-queue state machine (M5). DownloadManager owns the
/// side effects; slot allocation, pause/resume legality and retry
/// backoff live here so they are unit-testable without URLSession.
public enum DownloadQueuePolicy {
    /// Clamp the user preference to a sane range.
    public static func clampedConcurrency(_ value: Int) -> Int {
        min(5, max(1, value))
    }

    /// IDs that may start now: oldest queued first (queue is FIFO by
    /// enqueue order), limited by free slots.
    public static func startable(queued: [UUID], runningCount: Int,
                                 maxConcurrent: Int) -> [UUID] {
        let free = clampedConcurrency(maxConcurrent) - max(0, runningCount)
        guard free > 0 else { return [] }
        return Array(queued.prefix(free))
    }

    /// Exponential backoff for automatic transfer retries: 5 s, 15 s,
    /// 45 s; nil when attempts are exhausted (manual retry remains).
    public static func retryDelay(attempt: Int, maxAttempts: Int = 3) -> Double? {
        guard attempt >= 1, attempt <= maxAttempts else { return nil }
        return 5 * pow(3, Double(attempt - 1))
    }

    /// Whether a failure is worth an automatic retry. Cancellation and
    /// HTTP/client errors are not; transient network errors are.
    public static func isRetryable(_ error: any Error) -> Bool {
        if error is CancellationError { return false }
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .timedOut, .networkConnectionLost, .notConnectedToInternet,
             .cannotConnectToHost, .dnsLookupFailed, .resourceUnavailable:
            return true
        default:
            return false
        }
    }

    /// Storage-cap check. `limitBytes <= 0` means unlimited.
    public static func exceedsStorageLimit(currentBytes: Int64,
                                           limitBytes: Int64) -> Bool {
        limitBytes > 0 && currentBytes >= limitBytes
    }
}
