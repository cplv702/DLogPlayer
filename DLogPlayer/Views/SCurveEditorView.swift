import SwiftUI

struct SCurveEditorView: View {
    @Binding var points: [CurvePoint]
    @Binding var isEnabled: Bool
    var lumaHistogram: [Float]? = nil
    var onReset: () -> Void

    @State private var activePointID: Int?

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Toggle("S-Curve", isOn: $isEnabled)
                    .font(.subheadline.weight(.semibold))
                    .tint(.blue)

                Spacer()

                if let activeID = activePointID,
                   let pt = points.first(where: { $0.id == activeID }) {
                    Text(String(format: "In %.0f%%  Out %.0f%%", pt.x * 100, pt.y * 100))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.blue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.blue.opacity(0.15), in: Capsule())
                }

                Button("Reset") {
                    HapticFeedback.light()
                    onReset()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            // Preset chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SCurvePreset.allCases) { preset in
                        let isSelected = pointsMatch(preset.points)
                        Button {
                            HapticFeedback.selection()
                            isEnabled = true
                            points = preset.points
                        } label: {
                            Text(preset.rawValue)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? Color.blue.opacity(0.25) : Color.white.opacity(0.08),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .stroke(isSelected ? Color.blue : Color.clear, lineWidth: 1)
                                )
                                .foregroundStyle(isSelected ? .blue : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Interactive Curve Canvas
            GeometryReader { geo in
                let size = geo.size
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(white: 0.08))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                        )

                    Canvas { context, canvasSize in
                        drawHistogramBackdrop(in: &context, size: canvasSize)
                        drawGrid(in: &context, size: canvasSize)
                        drawDiagonal(in: &context, size: canvasSize)
                        drawSmoothCurve(in: &context, size: canvasSize)
                    }

                    ForEach(points) { point in
                        let pos = viewPosition(for: point, in: size)
                        let isActive = activePointID == point.id
                        Circle()
                            .fill(isActive ? Color.blue : Color.white)
                            .frame(width: isActive ? 18 : 14, height: isActive ? 18 : 14)
                            .overlay(
                                Circle()
                                    .stroke(Color.black.opacity(0.7), lineWidth: 2)
                            )
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .position(pos)
                    }
                }
                .opacity(isEnabled ? 1.0 : 0.45)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isEnabled { isEnabled = true }
                            if activePointID == nil {
                                activePointID = nearestPointID(to: value.location, in: size)
                            }
                            if let id = activePointID {
                                updatePoint(id: id, to: value.location, in: size)
                            }
                        }
                        .onEnded { _ in
                            activePointID = nil
                        }
                )
            }
            .frame(height: 175)
        }
    }

    private func viewPosition(for point: CurvePoint, in size: CGSize) -> CGPoint {
        let pad: CGFloat = 10
        let w = max(1, size.width - pad * 2)
        let h = max(1, size.height - pad * 2)
        return CGPoint(
            x: pad + CGFloat(point.x) * w,
            y: pad + CGFloat(1.0 - point.y) * h
        )
    }

    private func nearestPointID(to location: CGPoint, in size: CGSize) -> Int? {
        var bestID: Int?
        var bestDist = CGFloat.greatestFiniteMagnitude
        for point in points {
            let pos = viewPosition(for: point, in: size)
            let dist = hypot(pos.x - location.x, pos.y - location.y)
            if dist < bestDist {
                bestDist = dist
                bestID = point.id
            }
        }
        return bestID
    }

    private func updatePoint(id: Int, to location: CGPoint, in size: CGSize) {
        guard let idx = points.firstIndex(where: { $0.id == id }) else { return }
        let pad: CGFloat = 10
        let w = max(1, size.width - pad * 2)
        let h = max(1, size.height - pad * 2)

        let rawX = Double((location.x - pad) / w)
        let rawY = Double(1.0 - (location.y - pad) / h)
        let clampedY = max(0.0, min(1.0, rawY))

        var clampedX = points[idx].x
        if idx == 0 {
            clampedX = 0.0
        } else if idx == points.count - 1 {
            clampedX = 1.0
        } else {
            let minX = points[idx - 1].x + 0.05
            let maxX = points[idx + 1].x - 0.05
            clampedX = max(minX, min(maxX, rawX))
        }

        points[idx].x = clampedX
        points[idx].y = clampedY
    }

    private func drawHistogramBackdrop(in context: inout GraphicsContext, size: CGSize) {
        guard let bins = lumaHistogram, bins.count >= 2 else { return }
        let pad: CGFloat = 10
        let w = size.width - pad * 2
        let h = size.height - pad * 2
        let bottomY = pad + h

        var linePath = Path()
        for i in 0..<bins.count {
            let x = pad + (CGFloat(i) / CGFloat(bins.count - 1)) * w
            let clamped = CGFloat(max(0, min(1, bins[i])))
            let y = bottomY - clamped * (h * 0.88)
            let pt = CGPoint(x: x, y: y)
            if i == 0 {
                linePath.move(to: pt)
            } else {
                linePath.addLine(to: pt)
            }
        }

        var fillPath = linePath
        fillPath.addLine(to: CGPoint(x: pad + w, y: bottomY))
        fillPath.addLine(to: CGPoint(x: pad, y: bottomY))
        fillPath.closeSubpath()

        context.fill(fillPath, with: .color(.white.opacity(0.09)))
        context.stroke(linePath, with: .color(.white.opacity(0.16)), lineWidth: 1)
    }

    private func drawGrid(in context: inout GraphicsContext, size: CGSize) {
        let pad: CGFloat = 10
        let w = size.width - pad * 2
        let h = size.height - pad * 2
        var path = Path()
        for step in 1..<4 {
            let frac = CGFloat(step) / 4.0
            let x = pad + frac * w
            let y = pad + frac * h
            path.move(to: CGPoint(x: x, y: pad))
            path.addLine(to: CGPoint(x: x, y: pad + h))
            path.move(to: CGPoint(x: pad, y: y))
            path.addLine(to: CGPoint(x: pad + w, y: y))
        }
        context.stroke(path, with: .color(.white.opacity(0.08)), lineWidth: 1)
    }

    private func drawDiagonal(in context: inout GraphicsContext, size: CGSize) {
        let pad: CGFloat = 10
        var path = Path()
        path.move(to: CGPoint(x: pad, y: size.height - pad))
        path.addLine(to: CGPoint(x: size.width - pad, y: pad))
        context.stroke(
            path,
            with: .color(.white.opacity(0.18)),
            style: StrokeStyle(lineWidth: 1, dash: [4, 4])
        )
    }

    private func drawSmoothCurve(in context: inout GraphicsContext, size: CGSize) {
        let sorted = points.sorted { $0.x < $1.x }
        guard sorted.count >= 2 else { return }

        var path = Path()
        let samples = 64
        for i in 0...samples {
            let t = Double(i) / Double(samples)
            let y = evaluateCatmullRom(at: t, points: sorted)
            let pt = viewPosition(for: CurvePoint(id: -1, x: t, y: y), in: size)
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        context.stroke(path, with: .color(.blue), lineWidth: 2.2)
    }

    private func evaluateCatmullRom(at x: Double, points: [CurvePoint]) -> Double {
        if x <= points.first!.x { return points.first!.y }
        if x >= points.last!.x { return points.last!.y }

        var seg = 0
        for i in 0..<(points.count - 1) {
            if x >= points[i].x && x <= points[i + 1].x {
                seg = i
                break
            }
        }

        let p0 = points[max(0, seg - 1)]
        let p1 = points[seg]
        let p2 = points[seg + 1]
        let p3 = points[min(points.count - 1, seg + 2)]

        let span = max(1e-5, p2.x - p1.x)
        let u = (x - p1.x) / span
        let u2 = u * u
        let u3 = u2 * u

        let y = 0.5 * (
            (2.0 * p1.y) +
            (-p0.y + p2.y) * u +
            (2.0 * p0.y - 5.0 * p1.y + 4.0 * p2.y - p3.y) * u2 +
            (-p0.y + 3.0 * p1.y - 3.0 * p2.y + p3.y) * u3
        )
        return max(0.0, min(1.0, y))
    }

    private func pointsMatch(_ other: [CurvePoint]) -> Bool {
        guard points.count == other.count else { return false }
        for (a, b) in zip(points, other) {
            if abs(a.x - b.x) > 0.005 || abs(a.y - b.y) > 0.005 {
                return false
            }
        }
        return true
    }
}
