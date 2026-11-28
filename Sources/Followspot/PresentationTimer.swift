import AppKit
import PresentationKit

/// The presentation countdown: owns the clock, ticks while it runs, and drives the on-screen
/// display. The menu bar reads `menuBarTitle` via `onTick`.
@MainActor
final class PresentationTimer {
    private(set) var clock: CountdownClock
    private let settings = Settings.shared
    private let hud = TimerHUD()
    private var ticker: Timer?
    /// Called on every tick and state change (start/pause/reset/settings).
    var onTick: (() -> Void)?

    init() {
        clock = CountdownClock(duration: Settings.shared.timerMinutes * 60)
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var isRunning: Bool { clock.isRunning }
    var hasStarted: Bool { clock.hasStarted }
    var phase: CountdownClock.Phase { clock.phase(at: now, warnBefore: settings.timerWarnMinutes * 60) }
    var text: String { clock.display(at: now, countUp: settings.timerCountUp) }

    func toggle() {
        clock.duration = settings.timerMinutes * 60
        clock.toggle(at: now)
        updateTicker()
        refresh()
    }

    func reset() {
        clock.reset()
        updateTicker()
        refresh()
    }

    /// Re-read settings (length, display options) and redraw.
    func refresh() {
        clock.duration = settings.timerMinutes * 60
        let progress = clock.duration > 0 ? min(1, clock.elapsed(at: now) / clock.duration) : 1
        hud.update(
            visible: settings.timerShowOnScreen && clock.hasStarted,
            text: text, phase: phase, paused: !clock.isRunning, progress: progress)
        onTick?()
    }

    private func updateTicker() {
        ticker?.invalidate()
        ticker = nil
        guard clock.isRunning else { return }
        // 4 Hz keeps the seconds digit changing on time without measurable cost.
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }
}

extension CountdownClock.Phase {
    var color: NSColor {
        switch self {
        case .idle, .running: return .white
        case .warning: return .systemOrange
        case .overtime: return .systemRed
        }
    }
}

/// Small click-through clock windows in a screen corner, above the spotlight overlay.
@MainActor
final class TimerHUD {
    private var windows: [CGDirectDisplayID: HUDWindow] = [:]
    private let settings = Settings.shared

    func update(visible: Bool, text: String, phase: CountdownClock.Phase, paused: Bool, progress: Double) {
        guard visible else {
            for window in windows.values { window.orderOut(nil) }
            return
        }
        let screens = targetScreens()
        let ids = Set(screens.compactMap(\.displayID))
        for (id, w) in windows where !ids.contains(id) {
            w.orderOut(nil)
            windows[id] = nil
        }
        for screen in screens {
            guard let id = screen.displayID else { continue }
            let w = windows[id] ?? HUDWindow()
            windows[id] = w
            w.sharingType = settings.timerHideFromSharing ? .none : .readOnly
            w.hudView.configure(
                text: text, color: phase.color, paused: paused, progress: progress,
                fontSize: settings.timerSize)
            w.place(on: screen, corner: settings.timerCorner)
            if !w.isVisible { w.orderFrontRegardless() }
        }
    }

    private func targetScreens() -> [NSScreen] {
        let all = NSScreen.screens
        switch settings.timerDisplay {
        case "": return Array(all.prefix(1))  // screens[0] is the one with the menu bar
        case "*": return all
        case let name: return all.filter { $0.localizedName == name }.nilIfEmpty ?? Array(all.prefix(1))
        }
    }
}

extension Array {
    fileprivate var nilIfEmpty: Self? { isEmpty ? nil : self }
}

private final class HUDWindow: NSWindow {
    let hudView = HUDView()

    init() {
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)  // above the overlay
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = hudView
    }

    func place(on screen: NSScreen, corner: TimerCorner) {
        let size = hudView.fittingSize
        let area = screen.visibleFrame.insetBy(dx: 20, dy: 20)
        let x = (corner == .topLeft || corner == .bottomLeft) ? area.minX : area.maxX - size.width
        let y = (corner == .bottomLeft || corner == .bottomRight) ? area.minY : area.maxY - size.height
        let frame = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
        if frame != self.frame { setFrame(frame, display: true) }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class HUDView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let pauseIcon = NSImageView()
    private let track = CALayer()
    private let bar = CALayer()
    private var progress: Double = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.62).cgColor
        layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        layer?.borderWidth = 1
        track.backgroundColor = NSColor.white.withAlphaComponent(0.15).cgColor
        layer?.addSublayer(track)
        layer?.addSublayer(bar)
        pauseIcon.image = NSImage(systemSymbolName: "pause.fill", accessibilityDescription: "Paused")
        pauseIcon.contentTintColor = .white.withAlphaComponent(0.7)
        for v in [label, pauseIcon] as [NSView] { addSubview(v) }
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(text: String, color: NSColor, paused: Bool, progress: Double, fontSize: Double) {
        label.font = .monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold)
        label.stringValue = text
        label.textColor = paused ? color.withAlphaComponent(0.55) : color
        pauseIcon.isHidden = !paused
        pauseIcon.symbolConfiguration = .init(pointSize: fontSize * 0.55, weight: .bold)
        bar.backgroundColor = color.cgColor
        self.progress = progress
        let size = fittingSize
        if frame.size != size { setFrameSize(size) }
        needsLayout = true
    }

    private var padding: CGFloat { max(8, (label.font?.pointSize ?? 28) * 0.4) }

    override var fittingSize: NSSize {
        let text = label.intrinsicContentSize
        let icon = pauseIcon.isHidden ? 0 : pauseIcon.intrinsicContentSize.width + padding * 0.6
        return NSSize(width: ceil(text.width + icon + padding * 2), height: ceil(text.height + padding * 1.4))
    }

    override func layout() {
        super.layout()
        let p = padding
        layer?.cornerRadius = bounds.height * 0.28
        var x = p
        if !pauseIcon.isHidden {
            let s = pauseIcon.intrinsicContentSize
            pauseIcon.frame = NSRect(x: x, y: (bounds.height - s.height) / 2, width: s.width, height: s.height)
            x += s.width + p * 0.6
        }
        let t = label.intrinsicContentSize
        label.frame = NSRect(x: x, y: (bounds.height - t.height) / 2 + 1, width: t.width, height: t.height)
        // Thin progress line along the bottom edge.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let lineH: CGFloat = 3
        let inset = bounds.height * 0.28
        track.frame = NSRect(x: inset, y: 4, width: bounds.width - inset * 2, height: lineH)
        track.cornerRadius = lineH / 2
        bar.frame = NSRect(x: inset, y: 4, width: (bounds.width - inset * 2) * progress, height: lineH)
        bar.cornerRadius = lineH / 2
        CATransaction.commit()
    }
}
