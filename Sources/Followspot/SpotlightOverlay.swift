import AppKit
import QuartzCore

/// Full-screen click-through windows (one per display) that draw the current pointer mode:
/// spotlight (shade with a cut-out), red/green laser dot, or magnifier lens.
@MainActor
final class SpotlightOverlay {
    private var windows: [CGDirectDisplayID: OverlayWindow] = [:]
    private var tracker: Timer?
    private(set) var isVisible = false
    private let settings = Settings.shared
    private let magnifier = ScreenMagnifier()
    var onError: ((String) -> Void)?
    /// Trackpad/mouse travel (points) since the presenter last moved the pointer.
    private var manualTravel: CGFloat = 0
    private var mouseMonitor: Any?
    /// The presenter's highlight is held, and when the presenter last did anything.
    private var presenterHeld = false
    private var lastPresenterActivity: TimeInterval = 0
    private var loggedIgnoredMotion = false
    /// Re-hides shortly after the presenter goes quiet (see `presenterActivity`).
    private var trailingHides: [DispatchWorkItem] = []
    /// Mouse motion this soon after presenter activity is the presenter's own, not the trackpad.
    static let presenterMotionGrace: TimeInterval = 0.35

    init() {
        // Using the presenter hides the cursor, and it stays hidden (also after the overlay fades
        // out) until the trackpad or a mouse moves. Events that Followspot posts itself carry a
        // tag and are ignored. Global mouse monitors don't need Accessibility.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        ) { [weak self] event in
            let tag = event.cgEvent?.getIntegerValueField(.eventSourceUserData)
            guard tag != PresenterController.syntheticEventTag else { return }
            let travel = abs(event.deltaX) + abs(event.deltaY)
            MainActor.assumeIsolated { self?.manualPointerMoved(travel) }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildWindows() }
        }
        magnifier.onFrame = { [weak self] in self?.update(force: true) }
        magnifier.onError = { [weak self] msg in self?.onError?(msg) }
    }

    func show() {
        guard !isVisible else { return }
        isVisible = true
        rebuildWindows()
        lastMouse = nil
        trail.removeAll()
        manualTravel = 0
        if settings.hideCursor { CursorHider.hide() }
        update()
        for w in windows.values {
            // A window still fading out keeps its current opacity, so re-showing mid-fade
            // (e.g. the second tap of a double-tap) reverses smoothly instead of flashing.
            if !w.isVisible { w.alphaValue = 0 }
            w.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = settings.fadeDuration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            for w in windows.values { w.animator().alphaValue = 1 }
        }
        // Follow the cursor at display rate, whatever is moving it (presenter or mouse).
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        RunLoop.main.add(timer, forMode: .common)
        tracker = timer
    }

    func hide() {
        guard isVisible else { return }
        isVisible = false
        tracker?.invalidate()
        tracker = nil
        magnifier.stop()
        // The cursor deliberately stays hidden: it comes back when the trackpad/mouse moves.
        let current = Array(windows.values)
        NSAnimationContext.runAnimationGroup(
            { ctx in
                ctx.duration = settings.fadeDuration
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                for w in current { w.animator().alphaValue = 0 }
            },
            completionHandler: {
                MainActor.assumeIsolated {
                    guard !self.isVisible else { return }
                    for w in current { w.orderOut(nil) }
                }
            })
    }

    func toggle() { isVisible ? hide() : show() }

    /// The presenter is in use (tap, hold, release or motion): hide the cursor, even with no
    /// overlay up. Pass `held` when the highlight button changes.
    func presenterActivity(held: Bool? = nil) {
        if let held {
            presenterHeld = held
            loggedIgnoredMotion = false
        }
        lastPresenterActivity = ProcessInfo.processInfo.systemUptime
        manualTravel = 0
        guard settings.hideCursor else { return }
        CursorHider.hide()
        // Hovering a link or button lets the front app show the cursor again; when the
        // presenter stops right there, nothing else would re-hide it. Re-assert once it settles.
        for work in trailingHides { work.cancel() }
        trailingHides = [0.4, 1.2].map { delay in
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.settings.hideCursor, CursorHider.isHidden else { return }
                CursorHider.hide()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return work
        }
    }

    private func manualPointerMoved(_ travel: CGFloat) {
        guard CursorHider.isHidden else { return }
        // The Spotlight also sends a native mouse movement of its own, e.g. as the finger lifts
        // (just before the release notification): don't mistake that for the trackpad.
        let sinceActivity = ProcessInfo.processInfo.systemUptime - lastPresenterActivity
        // (A hold with no presenter traffic for seconds is treated as stale, e.g. a lost release.)
        let held = presenterHeld && sinceActivity < 5
        if held || sinceActivity < Self.presenterMotionGrace {
            if !loggedIgnoredMotion {
                debugLog("ignored untagged motion \(travel) (held=\(held) since=\(sinceActivity))")
                loggedIgnoredMotion = true
            }
            return
        }
        manualTravel += travel
        // A few points of travel, so resting a finger on the trackpad doesn't flash the cursor.
        if manualTravel > 6 {
            debugLog("cursor revealed by trackpad/mouse")
            CursorHider.show()
        }
    }

    /// Re-read settings (mode, sizes, colours) while visible.
    func refresh() {
        if settings.mode != .magnifier { magnifier.stop() }
        update(force: true)
    }

    private func rebuildWindows() {
        var seen = Set<CGDirectDisplayID>()
        for screen in NSScreen.screens {
            guard let id = screen.displayID else { continue }
            seen.insert(id)
            if let w = windows[id] {
                w.setFrame(screen.frame, display: true)
            } else {
                windows[id] = OverlayWindow(screen: screen, displayID: id)
            }
        }
        for (id, w) in windows where !seen.contains(id) {
            w.orderOut(nil)
            windows[id] = nil
        }
    }

    private var lastMouse: NSPoint?
    /// Recent cursor positions (global, oldest first) for the laser tail.
    private var trail: [(point: NSPoint, time: CFTimeInterval)] = []

    private func update(force: Bool = false) {
        guard isVisible else { return }
        let mouse = NSEvent.mouseLocation
        let mode = settings.mode
        let now = CACurrentMediaTime()
        let wantsTail = mode.laserColor != nil && settings.laserTail
        if wantsTail {
            if trail.last?.point != mouse { trail.append((mouse, now)) }
            let cutoff = now - settings.laserTailLength
            trail.removeAll { $0.time < cutoff }
            // The tail keeps shrinking while the cursor is still, so redraw every tick.
        } else {
            trail.removeAll()
            if !force, mouse == lastMouse { return }
        }
        lastMouse = mouse

        if mode == .magnifier, let active = windows.values.first(where: { $0.frame.contains(mouse) }) {
            magnifier.start(display: active.displayID)  // no-op if already streaming this display
        }

        for w in windows.values {
            let local = NSPoint(x: mouse.x - w.frame.minX, y: mouse.y - w.frame.minY)
            let onThisScreen = w.frame.contains(mouse)
            let frame = (mode == .magnifier && magnifier.displayID == w.displayID) ? magnifier.latestFrame : nil
            let tail =
                onThisScreen ? trail.map { NSPoint(x: $0.point.x - w.frame.minX, y: $0.point.y - w.frame.minY) } : []
            w.spotView.update(mode: mode, center: onThisScreen ? local : nil, magnifierFrame: frame, tail: tail)
        }
    }
}

private final class OverlayWindow: NSWindow {
    let spotView = SpotView()
    let displayID: CGDirectDisplayID

    init(screen: NSScreen, displayID: CGDirectDisplayID) {
        self.displayID = displayID
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        animationBehavior = .none
        spotView.frame = NSRect(origin: .zero, size: screen.frame.size)
        spotView.autoresizingMask = [.width, .height]
        contentView = spotView
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Layer-backed view drawing every mode.
private final class SpotView: NSView {
    private let shade = CAShapeLayer()
    private let border = CAShapeLayer()
    private let dot = CAShapeLayer()
    private let laserTail = CAShapeLayer()
    private let laserGlow = CAShapeLayer()
    private let laserCore = CAShapeLayer()
    private let lens = CALayer()
    private let lensRing = CAShapeLayer()
    private let settings = Settings.shared

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        shade.fillRule = .evenOdd
        border.fillColor = nil
        lens.masksToBounds = true
        lens.contentsGravity = .resize
        lens.magnificationFilter = .linear
        lensRing.fillColor = nil
        laserGlow.shadowOffset = .zero
        laserGlow.shadowOpacity = 1
        laserTail.shadowOffset = .zero
        laserTail.shadowOpacity = 0.9
        for l in [shade, border, dot, lens, lensRing, laserTail, laserGlow, laserCore] { layer?.addSublayer(l) }
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(mode: PointerMode, center: NSPoint?, magnifierFrame: IOSurface?, tail: [NSPoint] = []) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let h = bounds.height
        for l in [shade, border, dot, laserTail, laserGlow, laserCore, lensRing] { l.path = nil }
        lens.isHidden = true
        shade.frame = bounds
        shade.fillColor = settings.shadeColor.withAlphaComponent(settings.shadeOpacity).cgColor

        switch mode {
        case .spotlight:
            drawSpotlight(center: center, side: max(24, h * settings.spotSize / 100))

        case .redLaser, .greenLaser:
            guard let center, let color = mode.laserColor else { return }
            let d = settings.laserSize
            let r = CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d)
            laserGlow.path = CGPath(ellipseIn: r, transform: nil)
            laserGlow.fillColor = color.withAlphaComponent(0.85).cgColor
            laserGlow.shadowColor = color.cgColor
            laserGlow.shadowRadius = d * 0.9
            // Hot, slightly whiter core, like a real laser spot.
            let c = r.insetBy(dx: d * 0.3, dy: d * 0.3)
            laserCore.path = CGPath(ellipseIn: c, transform: nil)
            laserCore.fillColor = color.blended(withFraction: 0.55, of: .white)?.cgColor
            if tail.count >= 2 {
                laserTail.path = Self.taperedPath(tail + [center], maxWidth: d * 0.8)
                laserTail.fillColor = color.withAlphaComponent(0.55).cgColor
                laserTail.shadowColor = color.cgColor
                laserTail.shadowRadius = d * 0.5
            }

        case .magnifier:
            let side = max(40, h * settings.magnifierSize / 100)
            if settings.magnifierDim {
                drawSpotlight(center: center, side: side, showBorder: false)
            } else if center == nil {
                return
            }
            guard let center else { return }
            let rect = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
            if let magnifierFrame {
                lens.isHidden = false
                lens.frame = rect
                lens.cornerRadius = side / 2
                lens.contents = magnifierFrame
                // Source region (unit coords, bottom-left origin) that gets enlarged into the lens.
                let src = side / settings.zoom
                lens.contentsRect = CGRect(
                    x: (center.x - src / 2) / bounds.width,
                    y: (center.y - src / 2) / bounds.height,
                    width: src / bounds.width, height: src / bounds.height)
            }
            lensRing.path = CGPath(ellipseIn: rect, transform: nil)
            lensRing.lineWidth = 2
            lensRing.strokeColor = NSColor.white.withAlphaComponent(0.8).cgColor
            lensRing.shadowColor = NSColor.black.cgColor
            lensRing.shadowOpacity = 0.5
            lensRing.shadowRadius = 6
            lensRing.shadowOffset = .zero
        }
    }

    /// A filled outline around `points` (oldest first) whose width grows from 0 to `maxWidth`.
    static func taperedPath(_ points: [CGPoint], maxWidth: CGFloat) -> CGPath? {
        // Drop near-duplicate points so normals stay stable.
        var pts: [CGPoint] = []
        for p in points where pts.last.map({ hypot(p.x - $0.x, p.y - $0.y) > 0.5 }) ?? true { pts.append(p) }
        guard pts.count >= 2 else { return nil }
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        let n = pts.count
        for i in 0..<n {
            let a = pts[max(0, i - 1)]
            let b = pts[min(n - 1, i + 1)]
            var dx = b.x - a.x
            var dy = b.y - a.y
            let len = max(hypot(dx, dy), 0.0001)
            dx /= len
            dy /= len
            let w = maxWidth * CGFloat(i) / CGFloat(n - 1) / 2
            left.append(CGPoint(x: pts[i].x - dy * w, y: pts[i].y + dx * w))
            right.append(CGPoint(x: pts[i].x + dy * w, y: pts[i].y - dx * w))
        }
        let path = CGMutablePath()
        path.addLines(between: left + right.reversed())
        path.closeSubpath()
        return path
    }

    private func drawSpotlight(center: NSPoint?, side: CGFloat, showBorder: Bool = true) {
        let path = CGMutablePath()
        path.addRect(bounds)
        guard let center else {
            shade.path = path  // cursor is on another display: dim this one completely
            return
        }
        let rect = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        let hole: CGPath
        switch settings.shape {
        case .circle: hole = CGPath(ellipseIn: rect, transform: nil)
        case .roundedSquare:
            hole = CGPath(roundedRect: rect, cornerWidth: side * 0.18, cornerHeight: side * 0.18, transform: nil)
        case .square: hole = CGPath(rect: rect, transform: nil)
        }
        path.addPath(hole)
        shade.path = path

        if showBorder && settings.borderEnabled {
            border.path = hole
            border.lineWidth = settings.borderWidth
            border.strokeColor = settings.borderColor.cgColor
        }
        if settings.centerDot {
            let r: CGFloat = 4
            dot.path = CGPath(
                ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r), transform: nil)
            dot.fillColor = settings.borderColor.cgColor
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map {
            CGDirectDisplayID($0.uint32Value)
        }
    }
}
