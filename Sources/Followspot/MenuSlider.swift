import AppKit

/// A labelled slider that lives inside an NSMenu (title on the left, value on the right).
@MainActor
final class MenuSlider: NSView {
    let slider: NSSlider
    private let titleLabel = NSTextField(labelWithString: "")
    private let valueLabel = NSTextField(labelWithString: "")
    var format: (Double) -> String
    var onChange: ((Double) -> Void)?

    init(title: String, range: ClosedRange<Double>, format: @escaping (Double) -> String) {
        self.format = format
        slider = NSSlider(
            value: range.lowerBound, minValue: range.lowerBound, maxValue: range.upperBound, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 26))
        titleLabel.stringValue = title
        titleLabel.font = .menuFont(ofSize: 0)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        slider.controlSize = .small
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(changed)

        for v in [titleLabel, slider, valueLabel] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.widthAnchor.constraint(equalToConstant: 62),
            slider.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
            slider.centerYAnchor.constraint(equalTo: centerYAnchor),
            valueLabel.leadingAnchor.constraint(equalTo: slider.trailingAnchor, constant: 6),
            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            valueLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            valueLabel.widthAnchor.constraint(equalToConstant: 44),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, range: ClosedRange<Double>, value: Double) {
        titleLabel.stringValue = title
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.doubleValue = value
        valueLabel.stringValue = format(value)
    }

    func setEnabled(_ enabled: Bool) {
        slider.isEnabled = enabled
        titleLabel.textColor = enabled ? .labelColor : .disabledControlTextColor
        valueLabel.textColor = enabled ? .secondaryLabelColor : .disabledControlTextColor
    }

    @objc private func changed() {
        valueLabel.stringValue = format(slider.doubleValue)
        onChange?(slider.doubleValue)
    }
}
