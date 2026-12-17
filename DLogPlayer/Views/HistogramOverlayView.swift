import SwiftUI

struct HistogramOverlayView: View {
    let scopeMode: ScopeMode
    let histogram: HistogramData?
    let waveform: WaveformData?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(scopeMode == .waveform ? "LUMA WAVEFORM" : "RGB / LUMA")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
                if scopeMode == .histogram {
                    HStack(spacing: 4) {
                        dot(.red)
                        dot(.green)
                        dot(.blue)
                    }
                } else {
                    Text("IRE")
                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }

            Canvas { context, size in
                drawGrid(in: &context, size: size)

                if scopeMode == .histogram, let histogram {
                    drawChannel(histogram.r, color: Color.red.opacity(0.55), fill: true, in: &context, size: size)
                    drawChannel(histogram.g, color: Color.green.opacity(0.55), fill: true, in: &context, size: size)
                    drawChannel(histogram.b, color: Color.blue.opacity(0.65), fill: true, in: &context, size: size)
                    drawChannel(histogram.luma, color: Color.white.opacity(0.88), fill: false, in: &context, size: size)
                } else if scopeMode == .waveform, let waveform {
                    drawWaveform(waveform, in: &context, size: size)
                }
            }
            .frame(width: 152, height: 68)
        }
        .padding(8)
        .background(.ultraThinMaterial.opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
    }

    private func dot(_ color: Color) -> some View {
        Circle()
            .fill(color.opacity(0.9))
            .frame(width: 5, height: 5)
    }

    private func drawGrid(in context: inout GraphicsContext, size: CGSize) {
        var path = Path()
        if scopeMode == .histogram {
            for step in 1..<4 {
                let x = size.width * CGFloat(step) / 4.0
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
        } else {
            // Horizontal IRE lines (25%, 50%, 75%)
            for step in 1..<4 {
                let y = size.height * CGFloat(step) / 4.0
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
        context.stroke(path, with: .color(.white.opacity(0.14)), lineWidth: 0.75)
    }

    private func drawWaveform(_ waveform: WaveformData, in context: inout GraphicsContext, size: CGSize) {
        let colW = size.width / CGFloat(max(1, waveform.width))
        let binH = size.height / CGFloat(max(1, waveform.bins))

        for x in 0..<waveform.width {
            let col = waveform.columns[x]
            for b in 0..<waveform.bins {
                let density = col[b]
                if density < 0.04 { continue }
                let rect = CGRect(
                    x: CGFloat(x) * colW,
                    y: size.height - CGFloat(b + 1) * binH,
                    width: max(1.0, colW + 0.4),
                    height: max(1.0, binH + 0.4)
                )
                let color: Color = b >= waveform.bins - 2
                    ? Color.red.opacity(Double(min(1.0, density + 0.25)))
                    : Color.cyan.opacity(Double(density * 0.9))
                context.fill(Path(rect), with: .color(color))
            }
        }
    }

    private func drawChannel(
        _ bins: [Float],
        color: Color,
        fill: Bool,
        in context: inout GraphicsContext,
        size: CGSize
    ) {
        guard bins.count >= 2 else { return }
        var linePath = Path()
        let count = bins.count

        for i in 0..<count {
            let x = size.width * CGFloat(i) / CGFloat(count - 1)
            let y = size.height * (1.0 - CGFloat(max(0, min(1, bins[i]))))
            let pt = CGPoint(x: x, y: y)
            if i == 0 {
                linePath.move(to: pt)
            } else {
                linePath.addLine(to: pt)
            }
        }

        if fill {
            var fillPath = linePath
            fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
            fillPath.addLine(to: CGPoint(x: 0, y: size.height))
            fillPath.closeSubpath()
            context.fill(fillPath, with: .color(color.opacity(0.42)))
        }
        context.stroke(linePath, with: .color(color), lineWidth: fill ? 1.0 : 1.3)
    }
}
