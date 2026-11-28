import AppKit
import SwiftUI

enum SpotShape: String, CaseIterable, Identifiable {
    case circle, roundedSquare, square
    var id: String { rawValue }
    var label: String {
        switch self {
        case .circle: return "Circle"
        case .roundedSquare: return "Rounded square"
        case .square: return "Square"
        }
    }
}

enum TimerCorner: String, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight
    var id: String { rawValue }
    var label: String {
        switch self {
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        }
    }
}

enum PointerMode: String, CaseIterable, Identifiable {
    case spotlight, redLaser, greenLaser, magnifier
    var id: String { rawValue }
    var label: String {
        switch self {
        case .spotlight: return "Spotlight"
        case .redLaser: return "Red Laser"
        case .greenLaser: return "Green Laser"
        case .magnifier: return "Magnifier"
        }
    }
    var symbol: String {
        switch self {
        case .spotlight: return "light.max"
        case .redLaser, .greenLaser: return "smallcircle.filled.circle"
        case .magnifier: return "plus.magnifyingglass"
        }
    }
    var laserColor: NSColor? {
        switch self {
        case .redLaser: return NSColor(srgbRed: 1.0, green: 0.12, blue: 0.10, alpha: 1)
        case .greenLaser: return NSColor(srgbRed: 0.20, green: 1.0, blue: 0.15, alpha: 1)
        default: return nil
        }
    }
}

/// User preferences, persisted in UserDefaults.
final class Settings: ObservableObject {
    static let shared = Settings()

    @AppStorage("spotSize") var spotSize: Double = 32          // % of screen height
    @AppStorage("shadeOpacity") var shadeOpacity: Double = 0.65
    @AppStorage("shadeColor") var shadeColorHex: String = "#000000"
    @AppStorage("shape") var shapeRaw: String = SpotShape.circle.rawValue
    @AppStorage("borderEnabled") var borderEnabled: Bool = false
    @AppStorage("borderWidth") var borderWidth: Double = 3
    @AppStorage("borderColor") var borderColorHex: String = "#FFD60A"
    @AppStorage("centerDot") var centerDot: Bool = false
    @AppStorage("fadeDuration") var fadeDuration: Double = 0.25
    @AppStorage("pointerSpeed") var pointerSpeed: Double = 1.0
    @AppStorage("pointerAcceleration") var pointerAcceleration: Double = 1.4
    @AppStorage("enabled") var enabled: Bool = true
    @AppStorage("mode") var modeRaw: String = PointerMode.spotlight.rawValue
    @AppStorage("laserSize") var laserSize: Double = 16            // points (dot diameter)
    @AppStorage("magnifierSize") var magnifierSize: Double = 30    // % of screen height
    @AppStorage("zoom") var zoom: Double = 2.5
    @AppStorage("magnifierDim") var magnifierDim: Bool = false
    @AppStorage("hideCursor") var hideCursor: Bool = true
    @AppStorage("doubleTapToggle") var doubleTapToggle: Bool = true
    @AppStorage("laserTail") var laserTail: Bool = true
    @AppStorage("laserTailLength") var laserTailLength: Double = 0.3  // seconds of history

    // Presentation timer
    @AppStorage("timerMinutes") var timerMinutes: Double = 20
    @AppStorage("timerWarnMinutes") var timerWarnMinutes: Double = 2
    @AppStorage("timerCountUp") var timerCountUp: Bool = false
    @AppStorage("timerShowOnScreen") var timerShowOnScreen: Bool = true
    @AppStorage("timerShowInMenuBar") var timerShowInMenuBar: Bool = true
    @AppStorage("timerHideFromSharing") var timerHideFromSharing: Bool = true
    @AppStorage("timerCorner") var timerCornerRaw: String = TimerCorner.topRight.rawValue
    @AppStorage("timerSize") var timerSize: Double = 28              // font size, points
    /// "" = display with the menu bar, "*" = every display, otherwise a display's localized name.
    @AppStorage("timerDisplay") var timerDisplay: String = ""

    var timerCorner: TimerCorner {
        get { TimerCorner(rawValue: timerCornerRaw) ?? .topRight }
        set { timerCornerRaw = newValue.rawValue }
    }

    var mode: PointerMode {
        get { PointerMode(rawValue: modeRaw) ?? .spotlight }
        set { modeRaw = newValue.rawValue }
    }

    var shape: SpotShape {
        get { SpotShape(rawValue: shapeRaw) ?? .circle }
        set { shapeRaw = newValue.rawValue }
    }
    var shadeColor: NSColor { NSColor(hex: shadeColorHex) ?? .black }
    var borderColor: NSColor { NSColor(hex: borderColorHex) ?? .systemYellow }
}

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)),
                      Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}

extension Binding where Value == String {
    /// Bridges a hex-string preference to a SwiftUI Color.
    func asColor() -> Binding<Color> {
        Binding<Color>(
            get: { Color(nsColor: NSColor(hex: wrappedValue) ?? .black) },
            set: { wrappedValue = NSColor($0).hexString }
        )
    }
}
