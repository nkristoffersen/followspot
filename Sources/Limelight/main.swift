import AppKit
import HIDPP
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
    private let zoomSlider = MenuSlider(title: "Zoom", range: 1.25...6, format: { String(format: "%.1f×", $0) })
    private let screenRecordingItem = NSMenuItem(title: "", action: #selector(openScreenRecordingSettings), keyEquivalent: "")
    private var prefsWindow: NSWindow?
    private var previewWork: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--mode"), i + 1 < CommandLine.arguments.count,
           let m = PointerMode(rawValue: CommandLine.arguments[i + 1]) {
            settings.mode = m
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.appearsDisabled = true
        statusItem.menu = buildMenu()
        syncMenu()

        presenter.onStatusChange = { [weak self] status, battery in
            self?.statusMenuItem.title = status.label
            self?.batteryMenuItem.title = "Battery: " + (battery?.description ?? "–")
            if case .connected = status {
                self?.statusItem.button?.appearsDisabled = false
            } else {
                self?.statusItem.button?.appearsDisabled = true
            }
        }
        presenter.onHighlight = { [weak self] held in
            guard let self, self.settings.enabled else { return }
            self.previewWork?.cancel()
            held ? self.overlay.show() : self.overlay.hide()
        }
        overlay.onError = { [weak self] message in self?.showError(message) }
        presenter.start()
        if CommandLine.arguments.contains("--preview") { preview() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        CursorHider.show()
        presenter.stop()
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
        let sizeItem = NSMenuItem(); sizeItem.view = sizeSlider
        let zoomItem = NSMenuItem(); zoomItem.view = zoomSlider
        menu.addItem(sizeItem)
        menu.addItem(zoomItem)
        tailMenuItem.target = self
        menu.addItem(tailMenuItem)
        menu.addItem(.separator())

        enabledMenuItem.target = self
        menu.addItem(enabledMenuItem)
        menu.addItem(withTitle: "Preview", action: #selector(preview), keyEquivalent: "p").target = self
        menu.addItem(withTitle: "Preferences…", action: #selector(showPreferences), keyEquivalent: ",").target = self
        if !AXIsProcessTrusted() {
            menu.addItem(withTitle: "Grant Accessibility (smoother pointer)…", action: #selector(requestAccessibility),
                         keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Limelight", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    /// Reflect the current settings in the menu (mode checkmarks, context-sensitive sliders).
    private func syncMenu() {
        let mode = settings.mode
        statusItem.button?.image = NSImage(systemSymbolName: mode.symbol, accessibilityDescription: "Limelight")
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
        tailMenuItem.state = settings.laserTail ? .on : .off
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
        if !settings.enabled { overlay.hide() }
        syncMenu()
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
            let view = PreferencesView(onPreview: { [weak self] in self?.preview() },
                                       onChange: { [weak self] in self?.overlay.refresh(); self?.syncMenu() })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Limelight Preferences"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            prefsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        prefsWindow?.makeKeyAndOrderFront(nil)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
