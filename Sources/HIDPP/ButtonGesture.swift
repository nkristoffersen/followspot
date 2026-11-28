import Foundation

/// Turns press/release of the presenter's highlight button into overlay actions:
///
/// - Hold: overlay is shown while the button is held.
/// - Double-tap: toggles "sticky" mode, where the overlay stays on after release
///   (holding still moves it). Double-tap again to turn it off.
///
/// A single short tap keeps the overlay up for `doubleTapWindow` so the first tap of a
/// double-tap doesn't flicker; if no second tap follows, the overlay hides.
public struct ButtonGesture: Sendable {
    public enum Action: Equatable, Sendable {
        case show
        case hide
        /// Hide after the given delay unless cancelled by a following press.
        case scheduleHide(after: TimeInterval)
        case cancelScheduledHide
        /// Replay a native click after the delay unless a second tap cancels it.
        case scheduleClick(after: TimeInterval)
        case cancelScheduledClick
    }

    public var tapMaxDuration: TimeInterval
    public var doubleTapWindow: TimeInterval
    public var doubleTapEnabled: Bool
    public private(set) var isSticky = false

    private var pressedAt: TimeInterval?
    private var lastTapReleasedAt: TimeInterval?
    private var lastQuickTapAt: TimeInterval?

    public init(tapMaxDuration: TimeInterval = 0.3, doubleTapWindow: TimeInterval = 0.35, doubleTapEnabled: Bool = true)
    {
        self.tapMaxDuration = tapMaxDuration
        self.doubleTapWindow = doubleTapWindow
        self.doubleTapEnabled = doubleTapEnabled
    }

    public mutating func press(at time: TimeInterval) -> [Action] {
        guard pressedAt == nil else { return [] }  // repeated "held" reports
        pressedAt = time
        return [.cancelScheduledHide, .show]
    }

    public mutating func release(at time: TimeInterval) -> [Action] {
        guard let pressed = pressedAt else { return [] }
        pressedAt = nil
        guard doubleTapEnabled else { return [.hide] }

        let isTap = time - pressed <= tapMaxDuration
        if isTap, let last = lastTapReleasedAt, pressed - last <= doubleTapWindow {
            lastTapReleasedAt = nil
            isSticky.toggle()
            return isSticky ? [] : [.hide]
        }
        if isTap {
            lastTapReleasedAt = time
            return isSticky ? [] : [.scheduleHide(after: doubleTapWindow)]
        }
        // A hold: shows only while held, unless sticky.
        lastTapReleasedAt = nil
        return isSticky ? [] : [.hide]
    }

    /// A quick tap reported as a separate control (Spotlight 2 sends a tap on its touch surface
    /// as a left click, and only switches to the highlight control once held). Two taps within
    /// `doubleTapWindow` toggle sticky mode; a lone tap is replayed as a click.
    public mutating func tap(at time: TimeInterval) -> [Action] {
        guard doubleTapEnabled else { return [.scheduleClick(after: 0)] }
        if let last = lastQuickTapAt, time - last <= doubleTapWindow {
            lastQuickTapAt = nil
            isSticky.toggle()
            return [.cancelScheduledClick, .cancelScheduledHide, isSticky ? .show : .hide]
        }
        lastQuickTapAt = time
        return [.scheduleClick(after: doubleTapWindow)]
    }

    /// Drop all state (e.g. the device disconnected or the app was disabled).
    public mutating func reset() {
        isSticky = false
        pressedAt = nil
        lastTapReleasedAt = nil
        lastQuickTapAt = nil
    }
}
