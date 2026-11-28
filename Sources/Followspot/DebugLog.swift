import Foundation

/// Timestamped diagnostics on stderr; capture with `open --stderr <file> build/Followspot.app`.
func debugLog(_ message: @autoclosure () -> String) {
    let t = String(format: "%.3f", ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy: 1000))
    fputs("\(t) \(message())\n", stderr)
}
