import Foundation

/// A pausable presentation countdown that keeps counting into overtime.
///
/// Time is passed in explicitly (monotonic seconds, e.g. `ProcessInfo.systemUptime`), so the
/// clock is a plain value and easy to test.
public struct CountdownClock: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// Not started (or reset).
        case idle
        case running
        /// Within the warning window before the end.
        case warning
        /// Past the planned duration.
        case overtime
    }

    /// Planned length in seconds. Can be changed while running.
    public var duration: TimeInterval
    private var accumulated: TimeInterval = 0
    private var startedAt: TimeInterval?

    public init(duration: TimeInterval) {
        self.duration = duration
    }

    public var isRunning: Bool { startedAt != nil }
    /// Running or paused part-way through.
    public var hasStarted: Bool { isRunning || accumulated > 0 }

    public func elapsed(at now: TimeInterval) -> TimeInterval {
        accumulated + (startedAt.map { max(0, now - $0) } ?? 0)
    }

    /// Seconds left; negative once in overtime.
    public func remaining(at now: TimeInterval) -> TimeInterval {
        duration - elapsed(at: now)
    }

    public func phase(at now: TimeInterval, warnBefore: TimeInterval) -> Phase {
        guard hasStarted else { return .idle }
        let left = remaining(at: now)
        if left <= 0 { return .overtime }
        if left <= warnBefore { return .warning }
        return .running
    }

    public mutating func start(at now: TimeInterval) {
        guard startedAt == nil else { return }
        startedAt = now
    }

    public mutating func pause(at now: TimeInterval) {
        guard let s = startedAt else { return }
        accumulated += max(0, now - s)
        startedAt = nil
    }

    public mutating func toggle(at now: TimeInterval) {
        isRunning ? pause(at: now) : start(at: now)
    }

    public mutating func reset() {
        accumulated = 0
        startedAt = nil
    }

    /// Text for the display. Counting down, the remaining time is rounded *up*, so the clock
    /// shows the full length at the start and reaches 0:00 exactly at the end. In overtime, or
    /// when counting up, elapsed time is rounded down. Overtime is prefixed with "+".
    public func display(at now: TimeInterval, countUp: Bool = false) -> String {
        let left = remaining(at: now)
        if left <= 0 { return "+" + Self.format(Int((-left).rounded(.down))) }
        if countUp { return Self.format(Int(elapsed(at: now).rounded(.down))) }
        return Self.format(Int(left.rounded(.up)))
    }

    /// `m:ss`, or `h:mm:ss` from one hour.
    public static func format(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
