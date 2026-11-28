import SwiftUI

struct PreferencesView: View {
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
                Toggle("Hide the mouse cursor while showing", isOn: $settings.hideCursor)
                Toggle("Double-tap the top button to keep it on / turn it off", isOn: $settings.doubleTapToggle)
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
                LabeledSlider(title: "Acceleration", value: $settings.pointerAcceleration, range: 1...2.2, format: "%.1f")
            }
            HStack {
                Spacer()
                Button("Preview for 3 seconds", action: onPreview)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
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
        "\(doubleTapToggle)|\(modeRaw)|\(laserSize)|\(laserTail)|\(magnifierSize)|\(zoom)|\(magnifierDim)|\(spotSize)|\(shadeOpacity)|\(shadeColorHex)|\(shapeRaw)|\(borderEnabled)|\(borderWidth)|\(borderColorHex)|\(centerDot)"
    }
}
