import Foundation

/// Exact digital silence can be a valid input (for example BlackHole). Retry
/// once per monitoring session/wake, then offer recovery without a restart loop.
struct AudioInputHealth {
    enum Action: Equatable { case none, reconnect, explainSilence }

    private var retriedSilence = false

    mutating func evaluate(lastUpdate: TimeInterval, lastNonzeroUpdate: TimeInterval,
                           startedAt: TimeInterval, now: TimeInterval) -> Action {
        guard lastUpdate > 0 else { return .none }
        guard now - max(startedAt, lastNonzeroUpdate) >= 5 else { return .none }
        guard !retriedSilence else { return .explainSilence }
        retriedSilence = true
        return .reconnect
    }

    static func shouldRestartForConfigurationChange(isRunning: Bool, bindingMatches: Bool,
                                                     formatMatches: Bool) -> Bool {
        // Setup notifications can arrive after start() returns. Their arrival
        // time cannot distinguish a stale setup event from a broken route.
        // Silent/stalled buffers are handled separately by the bounded watchdog.
        !isRunning || !bindingMatches || !formatMatches
    }
}
