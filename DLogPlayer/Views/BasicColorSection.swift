import SwiftUI

struct BasicColorSection: View {
    @Binding var settings: GradingSettings

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Color Adjustments")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Reset Color") {
                    settings.resetColorControls()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            GradingSliderRow(
                title: "Exposure",
                valueText: String(format: "%+.2f EV", settings.exposure),
                value: $settings.exposure,
                range: -2.0...2.0,
                defaultValue: 0.0
            )

            GradingSliderRow(
                title: "Highlights",
                valueText: String(format: "%+.0f%%", settings.highlights * 100),
                value: $settings.highlights,
                range: -1.0...1.0,
                defaultValue: 0.0
            )

            GradingSliderRow(
                title: "Shadows",
                valueText: String(format: "%+.0f%%", settings.shadows * 100),
                value: $settings.shadows,
                range: -1.0...1.0,
                defaultValue: 0.0
            )

            GradingSliderRow(
                title: "Contrast",
                valueText: String(format: "%.2f", settings.contrast),
                value: $settings.contrast,
                range: 0.5...1.5,
                defaultValue: 1.0
            )

            GradingSliderRow(
                title: "Saturation",
                valueText: String(format: "%.2f", settings.saturation),
                value: $settings.saturation,
                range: 0.0...2.0,
                defaultValue: 1.0
            )

            GradingSliderRow(
                title: "Temp",
                valueText: temperatureLabel(settings.temperature),
                value: $settings.temperature,
                range: -1.0...1.0,
                defaultValue: 0.0
            )

            GradingSliderRow(
                title: "Tint",
                valueText: String(format: "%+.0f", settings.tint * 100),
                value: $settings.tint,
                range: -1.0...1.0,
                defaultValue: 0.0
            )

            GradingSliderRow(
                title: "Sharpen",
                valueText: String(format: "%.0f%%", settings.sharpening * 100),
                value: $settings.sharpening,
                range: 0.0...1.5,
                defaultValue: 0.0
            )

            GradingSliderRow(
                title: "Vignette",
                valueText: String(format: "%.0f%%", settings.vignette * 100),
                value: $settings.vignette,
                range: 0.0...1.5,
                defaultValue: 0.0
            )
        }
    }

    private func temperatureLabel(_ value: Double) -> String {
        let kelvinShift = Int((value * 2500).rounded())
        if kelvinShift == 0 { return "0" }
        return String(format: "%+dK", kelvinShift)
    }
}

struct GradingSliderRow: View {
    let title: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .onTapGesture(count: 2) {
                        value = defaultValue
                    }
                Spacer()
                Text(valueText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(abs(value - defaultValue) > 0.005 ? .blue : .secondary)
                    .onTapGesture(count: 2) {
                        value = defaultValue
                    }
            }
            Slider(value: $value, in: range)
                .tint(.blue)
        }
    }
}
