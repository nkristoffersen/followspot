import AppKit

// Background (LSUIElement) apps cannot hide the cursor with NSCursor/CGDisplayHideCursor
// unless the window-server connection opts in via this long-standing private property.
// Used by many utilities (e.g. Hammerspoon); if it ever goes away, hiding silently no-ops.
@_silgen_name("_CGSDefaultConnection")
private func _CGSDefaultConnection() -> Int32
@_silgen_name("CGSSetConnectionProperty")
private func CGSSetConnectionProperty(_ cid: Int32, _ target: Int32, _ key: CFString, _ value: CFTypeRef) -> Int32

/// Hides the system cursor on all displays while the overlay is shown. Calls are balanced.
@MainActor
enum CursorHider {
    private static var hidden = false
    static var isHidden: Bool { hidden }
    private static var enabledInBackground = false

    static func hide() {
        guard !hidden else { return }
        if !enabledInBackground {
            let conn = _CGSDefaultConnection()
            _ = CGSSetConnectionProperty(conn, conn, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
            enabledInBackground = true
        }
        CGDisplayHideCursor(CGMainDisplayID())
        hidden = true
    }

    static func show() {
        guard hidden else { return }
        CGDisplayShowCursor(CGMainDisplayID())
        hidden = false
    }
}
