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
                defaultValue: 0.0,
                gradientColors: [
                    Color(red: 0.22, green: 0.56, blue: 0.98),
                    Color(white: 0.85),
                    Color(red: 0.98, green: 0.60, blue: 0.16)
                ]
            )

            GradingSliderRow(
                title: "Tint",
                valueText: String(format: "%+.0f", settings.tint * 100),
                value: $settings.tint,
                range: -1.0...1.0,
                defaultValue: 0.0,
                gradientColors: [
                    Color(red: 0.22, green: 0.84, blue: 0.42),
                    Color(white: 0.85),
                    Color(red: 0.92, green: 0.28, blue: 0.82)
                ]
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
    var gradientColors: [Color]? = nil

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

            if let gradientColors {
                gradientSlider(colors: gradientColors)
            } else {
                Slider(value: $value, in: range)
                    .tint(.blue)
            }
        }
    }

    private func gradientSlider(colors: [Color]) -> some View {
        GeometryReader { geo in
            let thumbSize: CGFloat = 22
            let trackWidth = max(1, geo.size.width - thumbSize)
            let span = max(1e-5, range.upperBound - range.lowerBound)
            let fraction = max(0, min(1, (value - range.lowerBound) / span))
            let thumbX = thumbSize * 0.5 + CGFloat(fraction) * trackWidth

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: colors,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 8)
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(0.20), lineWidth: 0.8)
                    )

                // Center neutral tick mark
                Rectangle()
                    .fill(Color.black.opacity(0.45))
                    .frame(width: 1.5, height: 10)
                    .position(x: geo.size.width * 0.5, y: geo.size.height * 0.5)

                Circle()
                    .fill(Color.white)
                    .frame(width: thumbSize, height: thumbSize)
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                    .position(x: thumbX, y: geo.size.height * 0.5)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let normalized = (drag.location.x - thumbSize * 0.5) / trackWidth
                        let clamped = max(0, min(1, Double(normalized)))
                        value = range.lowerBound + clamped * span
                    }
            )
        }
        .frame(height: 28)
    }
}
