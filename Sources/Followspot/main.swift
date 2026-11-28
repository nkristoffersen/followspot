import AppKit
import HIDPP
import PresentationKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let overlay = SpotlightOverlay()
    private let presenter = PresenterController()
    private let settings = Settings.shared
    private var statusItem: NSStatusItem!
    private let statusMenuItem = NSMenuItem(title: "No presenter found", action: nil, keyEquivalent: "")
    private let batteryMenuItem = NSMenuItem(title: "Battery: –", action: nil, keyEquivalent: "")
    private let enabledMenuItem = NSMenuItem(title: "Enabled", action: #selector(toggleEnabled), keyEquivalent: "")
    private let tailMenuItem = NSMenuItem(title: "Laser Tail", action: #selector(toggleTail), keyEquivalent: "")
    private var modeItems: [PointerMode: NSMenuItem] = [:]
    private let sizeSlider = MenuSlider(title: "Size", range: 0...1, format: { _ in "" })
    private let darknessSlider = MenuSlider(
        title: "Darkness", range: 0.1...0.95, format: { String(format: "%.0f%%", $0 * 100) })
    private let zoomSlider = MenuSlider(title: "Zoom", range: 1.25...6, format: { String(format: "%.1f×", $0) })
    private let screenRecordingItem = NSMenuItem(
        title: "", action: #selector(openScreenRecordingSettings), keyEquivalent: "")
    private var prefsWindow: NSWindow?
    private var previewWork: DispatchWorkItem?
    private var gesture = ButtonGesture()
    private var scheduledHide: DispatchWorkItem?
    private var scheduledClick: DispatchWorkItem?
    private let doubleTapMenuItem = NSMenuItem(
        title: "Double-Tap to Toggle", action: #selector(toggleDoubleTap), keyEquivalent: "")
    private let hideCursorMenuItem = NSMenuItem(
        title: "Hide Cursor While Using Remote", action: #selector(toggleHideCursor), keyEquivalent: "")
    private let timer = PresentationTimer()
    private let timerToggleItem = NSMenuItem(title: "Start Timer", action: #selector(toggleTimer), keyEquivalent: "t")
    private let timerResetItem = NSMenuItem(title: "Reset Timer", action: #selector(resetTimer), keyEquivalent: "")
    private let timerOnScreenItem = NSMenuItem(
        title: "Show Timer on Screen", action: #selector(toggleTimerOnScreen), keyEquivalent: "")
    private let timerLengthSlider = MenuSlider(
        title: "Length", range: 1...120, format: { String(format: "%.0f min", $0) })

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--mode"), i + 1 < CommandLine.arguments.count,
            let m = PointerMode(rawValue: CommandLine.arguments[i + 1])
        {
            settings.mode = m
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = .followspotMenuBarIcon
        statusItem.button?.appearsDisabled = true
        statusItem.menu = buildMenu()
        syncMenu()

        presenter.onStatusChange = { [weak self] status, battery in
            self?.statusMenuItem.title = status.label
            // Only on a real disconnect: the presenter also goes "asleep" after idling, and a
            // double-tapped (sticky) overlay must survive that.
            if case .searching = status { self?.resetOverlay() }
            self?.batteryMenuItem.title = "Battery: " + (battery?.description ?? "–")
            if case .connected = status {
                self?.statusItem.button?.appearsDisabled = false
            } else {
                self?.statusItem.button?.appearsDisabled = true
            }
        }
        presenter.onHighlight = { [weak self] held in
            debugLog("highlight held=\(held) enabled=\(self?.settings.enabled ?? false)")
            guard let self, self.settings.enabled else { return }
            self.previewWork?.cancel()
            self.gesture.doubleTapEnabled = self.settings.doubleTapToggle
            let now = ProcessInfo.processInfo.systemUptime
            self.perform(held ? self.gesture.press(at: now) : self.gesture.release(at: now))
            if held { self.overlay.presenterActivity() }  // hide the cursor (stays hidden until the trackpad moves)
        }
        presenter.onTap = { [weak self] in
            debugLog("tap enabled=\(self?.settings.enabled ?? false)")
            guard let self else { return }
            guard self.settings.enabled else {
                self.postClick()
                return
            }
            self.overlay.presenterActivity()
            self.previewWork?.cancel()
            self.gesture.doubleTapEnabled = self.settings.doubleTapToggle
            self.perform(self.gesture.tap(at: ProcessInfo.processInfo.systemUptime))
        }
        presenter.setTapDiverted(settings.doubleTapToggle)
        timer.onTick = { [weak self] in self?.updateTimerUI() }
        presenter.onPointerMoved = { [weak self] in self?.overlay.presenterActivity() }
        overlay.onError = { [weak self] message in self?.showError(message) }
        presenter.start()
        if CommandLine.arguments.contains("--preview") { preview() }
        if CommandLine.arguments.contains("--start-timer") { timer.toggle() }
        if CommandLine.arguments.contains("--preferences") { showPreferences() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        CursorHider.show()
        presenter.stop()
    }

    private func perform(_ actions: [ButtonGesture.Action]) {
        debugLog("gesture -> \(actions) sticky=\(gesture.isSticky)")
        for action in actions {
            switch action {
            case .show:
                overlay.show()
            case .hide:
                overlay.hide()
            case .cancelScheduledHide:
                scheduledHide?.cancel()
                scheduledHide = nil
            case .scheduleHide(let delay):
                scheduledHide?.cancel()
                let work = DispatchWorkItem { [weak self] in self?.overlay.hide() }
                scheduledHide = work
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            case .cancelScheduledClick:
                scheduledClick?.cancel()
                scheduledClick = nil
            case .scheduleClick(let delay):
                scheduledClick?.cancel()
                let work = DispatchWorkItem { [weak self] in self?.postClick() }
                scheduledClick = work
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            }
        }
    }

    /// Replays the tap as the left click it would natively have been. Posting mouse events
    /// needs Accessibility; without it the lone tap is dropped.
    private func postClick() {
        guard AXIsProcessTrusted(), let location = CGEvent(source: nil)?.location else {
            debugLog("click dropped (no Accessibility)")
            return
        }
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            guard
                let ev = CGEvent(
                    mouseEventSource: nil, mouseType: type, mouseCursorPosition: location,
                    mouseButton: .left)
            else { continue }
            ev.setIntegerValueField(.eventSourceUserData, value: PresenterController.syntheticEventTag)
            ev.post(tap: .cghidEventTap)
        }
    }

    /// Turn the overlay off and forget any sticky (double-tapped) state.
    private func resetOverlay() {
        CursorHider.show()  // e.g. the presenter disconnected or the app was disabled
        gesture.reset()
        scheduledHide?.cancel()
        scheduledHide = nil
        overlay.hide()
    }

    // MARK: Menu

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        statusMenuItem.isEnabled = false
        batteryMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)
        menu.addItem(batteryMenuItem)
        screenRecordingItem.target = self
        screenRecordingItem.isHidden = !(settings.mode == .magnifier && !CGPreflightScreenCaptureAccess())
        screenRecordingItem.title = "Magnifier needs Screen Recording permission. Open Settings…"
        menu.addItem(screenRecordingItem)
        menu.addItem(.separator())

        menu.addItem(NSMenuItem.sectionHeader(title: "Mode"))
        for (i, mode) in PointerMode.allCases.enumerated() {
            let item = NSMenuItem(title: mode.label, action: #selector(selectMode(_:)), keyEquivalent: "\(i + 1)")
            item.target = self
            item.representedObject = mode.rawValue
            item.image = NSImage(systemSymbolName: mode.symbol, accessibilityDescription: nil)
            modeItems[mode] = item
            menu.addItem(item)
        }
        menu.addItem(.separator())

        sizeSlider.onChange = { [weak self] value in self?.sizeChanged(value) }
        zoomSlider.onChange = { [weak self] value in
            self?.settings.zoom = value
            self?.overlay.refresh()
        }
        let sizeItem = NSMenuItem()
        sizeItem.view = sizeSlider
        let zoomItem = NSMenuItem()
        zoomItem.view = zoomSlider
        darknessSlider.onChange = { [weak self] value in
            self?.settings.shadeOpacity = value
            self?.overlay.refresh()
        }
        let darknessItem = NSMenuItem()
        darknessItem.view = darknessSlider
        menu.addItem(sizeItem)
        menu.addItem(darknessItem)
        menu.addItem(zoomItem)
        tailMenuItem.target = self
        menu.addItem(tailMenuItem)
        menu.addItem(.separator())
        doubleTapMenuItem.target = self
        menu.addItem(doubleTapMenuItem)
        hideCursorMenuItem.target = self
        menu.addItem(hideCursorMenuItem)
        menu.addItem(.separator())

        menu.addItem(NSMenuItem.sectionHeader(title: "Timer"))
        for item in [timerToggleItem, timerResetItem, timerOnScreenItem] { item.target = self }
        menu.addItem(timerToggleItem)
        menu.addItem(timerResetItem)
        timerLengthSlider.onChange = { [weak self] value in
            self?.settings.timerMinutes = value.rounded()
            self?.timer.refresh()
        }
        let lengthItem = NSMenuItem()
        lengthItem.view = timerLengthSlider
        menu.addItem(lengthItem)
        menu.addItem(timerOnScreenItem)
        menu.addItem(.separator())

        enabledMenuItem.target = self
        menu.addItem(enabledMenuItem)
        menu.addItem(withTitle: "Preview", action: #selector(preview), keyEquivalent: "p").target = self
        menu.addItem(withTitle: "Preferences…", action: #selector(showPreferences), keyEquivalent: ",").target = self
        if !AXIsProcessTrusted() {
            menu.addItem(
                withTitle: "Grant Accessibility (smoother pointer)…", action: #selector(requestAccessibility),
                keyEquivalent: ""
            ).target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Followspot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    /// Reflect the current settings in the menu (mode checkmarks, context-sensitive sliders).
    private func syncMenu() {
        let mode = settings.mode
        for (m, item) in modeItems { item.state = m == mode ? .on : .off }
        enabledMenuItem.state = settings.enabled ? .on : .off

        switch mode {
        case .spotlight:
            sizeSlider.format = { String(format: "%.0f%%", $0) }
            sizeSlider.configure(title: "Size", range: 8...80, value: settings.spotSize)
        case .redLaser, .greenLaser:
            sizeSlider.format = { String(format: "%.0f pt", $0) }
            sizeSlider.configure(title: "Size", range: 6...48, value: settings.laserSize)
        case .magnifier:
            sizeSlider.format = { String(format: "%.0f%%", $0) }
            sizeSlider.configure(title: "Size", range: 10...80, value: settings.magnifierSize)
        }
        zoomSlider.configure(title: "Zoom", range: 1.25...6, value: settings.zoom)
        zoomSlider.setEnabled(mode == .magnifier)
        darknessSlider.configure(title: "Darkness", range: 0.1...0.95, value: settings.shadeOpacity)
        // The shade is drawn in spotlight mode, and in magnifier mode with "Dim around the lens".
        darknessSlider.setEnabled(mode == .spotlight || (mode == .magnifier && settings.magnifierDim))
        tailMenuItem.state = settings.laserTail ? .on : .off
        doubleTapMenuItem.state = settings.doubleTapToggle ? .on : .off
        hideCursorMenuItem.state = settings.hideCursor ? .on : .off
        if !settings.hideCursor { CursorHider.show() }  // also catches the Preferences toggle
        timerLengthSlider.configure(title: "Length", range: 1...120, value: settings.timerMinutes)
        timerOnScreenItem.state = settings.timerShowOnScreen ? .on : .off
        updateTimerUI()
        presenter.setTapDiverted(settings.doubleTapToggle)  // also catches the Preferences toggle
        tailMenuItem.isHidden = mode.laserColor == nil
    }

    private func sizeChanged(_ value: Double) {
        switch settings.mode {
        case .spotlight: settings.spotSize = value
        case .redLaser, .greenLaser: settings.laserSize = value
        case .magnifier: settings.magnifierSize = value
        }
        overlay.refresh()
    }

    func menuWillOpen(_ menu: NSMenu) {
        if CGPreflightScreenCaptureAccess() { screenRecordingItem.isHidden = true }
        syncMenu()
        presenter.refreshBattery()
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = PointerMode(rawValue: raw) else { return }
        settings.mode = mode
        syncMenu()
        overlay.refresh()
    }

    @objc private func toggleTail() {
        settings.laserTail.toggle()
        syncMenu()
    }

    @objc private func toggleEnabled() {
        settings.enabled.toggle()
        if !settings.enabled { resetOverlay() }
        syncMenu()
    }

    @objc private func toggleDoubleTap() {
        settings.doubleTapToggle.toggle()
        if !settings.doubleTapToggle { resetOverlay() }  // don't leave it stuck on
        syncMenu()
    }

    @objc private func toggleHideCursor() {
        settings.hideCursor.toggle()
        // Turning it on takes effect at the next remote use; turning it off shows the cursor
        // now (in syncMenu).
        syncMenu()
    }

    // MARK: Timer

    @objc private func toggleTimer() { timer.toggle() }
    @objc private func resetTimer() { timer.reset() }

    @objc private func toggleTimerOnScreen() {
        settings.timerShowOnScreen.toggle()
        syncMenu()
        timer.refresh()
    }

    /// Menu items and the menu-bar clock.
    private func updateTimerUI() {
        timerToggleItem.title = timer.isRunning ? "Pause Timer" : (timer.hasStarted ? "Resume Timer" : "Start Timer")
        timerResetItem.isEnabled = timer.hasStarted
        guard let button = statusItem?.button else { return }
        if settings.timerShowInMenuBar && timer.hasStarted {
            statusItem.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeading
            let phase = timer.phase
            var attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
            ]
            if phase == .warning || phase == .overtime {
                attrs[.foregroundColor] = phase.color
            } else if !timer.isRunning {
                attrs[.foregroundColor] = NSColor.secondaryLabelColor
            }
            button.attributedTitle = NSAttributedString(string: " " + timer.text, attributes: attrs)
        } else if statusItem.length != NSStatusItem.squareLength {
            statusItem.length = NSStatusItem.squareLength
            button.title = ""
            button.imagePosition = .imageOnly
        }
    }

    @objc private func preview() {
        previewWork?.cancel()
        overlay.show()
        let work = DispatchWorkItem { [weak self] in self?.overlay.hide() }
        previewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    @objc private func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(opts)
    }

    /// Non-modal: surfaces a permission problem as a clickable menu item.
    private func showError(_ message: String) {
        screenRecordingItem.title = message + " Open Settings…"
        screenRecordingItem.isHidden = false
    }

    @objc private func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showPreferences() {
        if prefsWindow == nil {
            let view = PreferencesView(
                onPreview: { [weak self] in self?.preview() },
                onChange: { [weak self] in
                    self?.overlay.refresh()
                    self?.syncMenu()
                    self?.timer.refresh()
                })
            let hosting = NSHostingController(rootView: view)
            hosting.sizingOptions = [.minSize]  // resizable: SwiftUI only sets the minimum
            let window = NSWindow(contentViewController: hosting)
            window.title = "Followspot Preferences"
            window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
            window.setContentSize(NSSize(width: PreferencesView.initialWidth, height: PreferencesView.initialHeight))
            window.setFrameAutosaveName("FollowspotPreferences")  // remember the user's size
            window.isReleasedWhenClosed = false
            window.center()
            prefsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        prefsWindow?.makeKeyAndOrderFront(nil)
    }
}

extension NSImage {
    /// The logo's menu-bar glyph (design/logo/concept-2-menubar.svg): a spot with two fading
    /// echoes trailing behind it. Drawn in code as a template so it adapts to the menu bar.
    static let followspotMenuBarIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            for (x, y, r, alpha) in [(5.6, 12.4, 4.2, 0.25), (8.4, 9.8, 4.7, 0.35), (11.6, 6.6, 5.2, 1.0)] {
                NSColor.black.withAlphaComponent(alpha).setFill()
                NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Followspot"
        return image
    }()
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
