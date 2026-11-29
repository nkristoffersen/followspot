import AppKit

// Background (LSUIElement) apps cannot hide the cursor with NSCursor/CGDisplayHideCursor
// unless the window-server connection opts in via this long-standing private property.
// Used by many utilities (e.g. Hammerspoon); if it ever goes away, hiding silently no-ops.
@_silgen_name("_CGSDefaultConnection")
private func cgsDefaultConnection() -> Int32
@_silgen_name("CGSSetConnectionProperty")
private func cgsSetConnectionProperty(_ cid: Int32, _ target: Int32, _ key: CFString, _ value: CFTypeRef) -> Int32

/// Hides the system cursor on all displays while the presenter is in use.
///
/// The window server keeps a hide counter, but other apps can undo a background app's hide:
/// activating an app (or the front app setting its own cursor, e.g. a browser over a link)
/// resets the counter to zero and shows the cursor again. So while we want it hidden,
/// `hide()` re-asserts with another hide call (never show+hide, which could flash), and
/// `show()` balances every hide we made. Surplus shows are harmless: the counter stops at zero.
@MainActor
enum CursorHider {
    private static var hideCalls = 0
    private static var lastAssert: TimeInterval = 0
    private static var enabledInBackground = false
    private static var activationObserver: NSObjectProtocol?
    /// How often presenter activity may re-assert while already hidden.
    static let reassertInterval: TimeInterval = 0.25

    static var isHidden: Bool { hideCalls > 0 }

    static func hide() {
        let now = ProcessInfo.processInfo.systemUptime
        if isHidden, now - lastAssert < reassertInterval { return }
        if !enabledInBackground {
            let conn = cgsDefaultConnection()
            _ = cgsSetConnectionProperty(conn, conn, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
            enabledInBackground = true
            // Switching apps (e.g. into a presentation) resets the hide counter, sometimes only
            // after the notification arrives: re-hide right away and once more shortly after.
            activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { _ in
                MainActor.assumeIsolated { if isHidden { assertHidden() } }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    MainActor.assumeIsolated { if isHidden { assertHidden() } }
                }
            }
        }
        assertHidden()
    }

    static func show() {
        guard isHidden else { return }
        for _ in 0..<hideCalls { CGDisplayShowCursor(CGMainDisplayID()) }
        hideCalls = 0
    }

    private static func assertHidden() {
        CGDisplayHideCursor(CGMainDisplayID())
        hideCalls += 1
        lastAssert = ProcessInfo.processInfo.systemUptime
    }
}
