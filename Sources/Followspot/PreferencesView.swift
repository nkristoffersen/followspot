import SwiftUI

struct PreferencesView: View {
    static let initialWidth: CGFloat = 460
    /// Tall enough for most sections, but never taller than the screen.
    static var initialHeight: CGFloat { min(720, (NSScreen.main?.visibleFrame.height ?? 800) - 80) }

    @ObservedObject var settings = Settings.shared
    var onPreview: () -> Void
    var onChange: () -> Void

    var body: some View {
        Form {
            Section("Mode") {
                Picker("Pointer", selection: $settings.modeRaw) {
                    ForEach(PointerMode.allCases) { Text($0.label).tag($0.rawValue) }
                }
            }
            Section("General") {
                Toggle("Hide the cursor while using the remote (trackpad brings it back)", isOn: $settings.hideCursor)
                Toggle("Double-tap the remote to keep it on / turn it off", isOn: $settings.doubleTapToggle)
            }
            Section("Timer") {
                LabeledSlider(
                    title: "Length", value: $settings.timerMinutes.stepped(1), range: 1...120, format: "%.0f min")
                LabeledSlider(
                    title: "Warn", value: $settings.timerWarnMinutes.stepped(0.5), range: 0...10, format: "%.1f min")
                Toggle("Count up (elapsed) instead of down", isOn: $settings.timerCountUp)
                Toggle("Show in the menu bar", isOn: $settings.timerShowInMenuBar)
                Toggle("Show on screen", isOn: $settings.timerShowOnScreen)
                Group {
                    Picker("Display", selection: $settings.timerDisplay) {
                        Text("Display with the menu bar").tag("")
                        Text("All displays").tag("*")
                        ForEach(NSScreen.screens.map(\.localizedName), id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Corner", selection: $settings.timerCornerRaw) {
                        ForEach(TimerCorner.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    LabeledSlider(title: "Size", value: $settings.timerSize, range: 14...72, format: "%.0f pt")
                    Toggle("Hide from screen sharing and recordings", isOn: $settings.timerHideFromSharing)
                }
                .disabled(!settings.timerShowOnScreen)
            }
            Section("Laser") {
                LabeledSlider(title: "Size", value: $settings.laserSize, range: 6...48, format: "%.0f pt")
                Toggle("Tail", isOn: $settings.laserTail)
                LabeledSlider(title: "Tail length", value: $settings.laserTailLength, range: 0.1...0.8, format: "%.2fs")
                    .disabled(!settings.laserTail)
            }
            Section("Magnifier") {
                LabeledSlider(title: "Size", value: $settings.magnifierSize, range: 10...80, format: "%.0f%%")
                LabeledSlider(title: "Zoom", value: $settings.zoom, range: 1.25...6, format: "%.1f×")
                Toggle("Dim around the lens", isOn: $settings.magnifierDim)
            }
            Section("Spotlight") {
                Picker("Shape", selection: $settings.shapeRaw) {
                    ForEach(SpotShape.allCases) { Text($0.label).tag($0.rawValue) }
                }
                LabeledSlider(title: "Size", value: $settings.spotSize, range: 8...80, format: "%.0f%%")
                Toggle("Center dot", isOn: $settings.centerDot)
            }
            Section("Shade") {
                ColorPicker("Color", selection: $settings.shadeColorHex.asColor(), supportsOpacity: false)
                LabeledSlider(title: "Opacity", value: $settings.shadeOpacity, range: 0.1...0.95, format: "%.2f")
                LabeledSlider(title: "Fade", value: $settings.fadeDuration, range: 0...0.6, format: "%.2fs")
            }
            Section("Border") {
                Toggle("Show border", isOn: $settings.borderEnabled)
                ColorPicker("Color", selection: $settings.borderColorHex.asColor(), supportsOpacity: false)
                    .disabled(!settings.borderEnabled)
                LabeledSlider(title: "Width", value: $settings.borderWidth, range: 1...12, format: "%.0f pt")
                    .disabled(!settings.borderEnabled)
            }
            Section("Pointer (while holding the top button)") {
                LabeledSlider(title: "Speed", value: $settings.pointerSpeed, range: 0.2...4, format: "%.1f×")
                LabeledSlider(
                    title: "Acceleration", value: $settings.pointerAcceleration, range: 1...2.2, format: "%.1f")
            }
            HStack {
                Spacer()
                Button("Preview for 3 seconds", action: onPreview)
            }
        }
        .formStyle(.grouped)
        // A grouped Form is a scroll view with no intrinsic height, so give it a minimum (and the
        // window an initial size); otherwise the window collapses to just its title bar.
        .frame(minWidth: 420, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)
        .onChange(of: settings.objectWillChangeToken) { _, _ in onChange() }
    }
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: String

    var body: some View {
        HStack {
            Text(title)
            Slider(value: $value, in: range)
            Text(String(format: format, value)).monospacedDigit().frame(width: 56, alignment: .trailing)
        }
    }
}

extension Settings {
    /// A value that changes whenever any visual preference changes.
    var objectWillChangeToken: String {
        "\(hideCursor)|\(timerMinutes)|\(timerWarnMinutes)|\(timerCountUp)|\(timerShowInMenuBar)|\(timerShowOnScreen)|\(timerDisplay)|\(timerCornerRaw)|\(timerSize)|\(timerHideFromSharing)|\(doubleTapToggle)|\(modeRaw)|\(laserSize)|\(laserTail)|\(magnifierSize)|\(zoom)|\(magnifierDim)|\(spotSize)|\(shadeOpacity)|\(shadeColorHex)|\(shapeRaw)|\(borderEnabled)|\(borderWidth)|\(borderColorHex)|\(centerDot)"
    }
}

extension Binding where Value == Double {
    /// Snaps slider values to multiples of `step`.
    fileprivate func stepped(_ step: Double) -> Binding<Double> {
        Binding(get: { wrappedValue }, set: { wrappedValue = ($0 / step).rounded() * step })
    }
}
