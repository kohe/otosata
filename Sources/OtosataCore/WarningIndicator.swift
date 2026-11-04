/// Keeps a detected warning visible across UI refreshes, even if the sound ends
/// immediately after crossing the continuous-duration boundary.
public struct WarningIndicator {
    private var visibleUntil = -Double.infinity
    public init() {}

    public mutating func update(triggered: Bool, now: Double) -> Bool {
        guard now.isFinite else { return false }
        if triggered { visibleUntil = now + 1 }
        return now < visibleUntil
    }

    public mutating func reset() { visibleUntil = -.infinity }
}
