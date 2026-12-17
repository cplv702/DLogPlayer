import SwiftUI
import AVFoundation

struct VideoComparisonOverlay: View {
    @Binding var splitPosition: Double
    let videoSize: CGSize?
    var isZoomed: Bool = false

    var body: some View {
        GeometryReader { geo in
            let fittedRect = fittedVideoRect(in: geo.size)
            let lineX = fittedRect.minX + fittedRect.width * CGFloat(splitPosition)

            ZStack(alignment: .topLeading) {
                if !isZoomed {
                    // Full-frame drag surface at 1x so sliding anywhere across the video moves the split bar smoothly
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let normalized = (value.location.x - fittedRect.minX) / max(1, fittedRect.width)
                                    splitPosition = max(0.0, min(1.0, Double(normalized)))
                                }
                        )
                }

                // Labels at top of the fitted video frame
                HStack {
                    if splitPosition > 0.12 {
                        badge("ORIGINAL")
                    }
                    Spacer()
                    if splitPosition < 0.88 {
                        badge("GRADED")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .frame(width: fittedRect.width)
                .position(x: fittedRect.midX, y: fittedRect.minY + 20)
                .allowsHitTesting(false)

                // Vertical wipe line + draggable grip
                ZStack {
                    Rectangle()
                        .fill(Color.white.opacity(0.92))
                        .frame(width: 2, height: fittedRect.height)
                        .shadow(color: .black.opacity(0.6), radius: 2)

                    Circle()
                        .fill(Color.blue)
                        .frame(width: 34, height: 34)
                        .overlay(
                            Image(systemName: "arrow.left.and.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                        )
                        .overlay(
                            Circle()
                                .stroke(Color.white, lineWidth: 2)
                        )
                        .shadow(color: .black.opacity(0.5), radius: 4)
                }
                .frame(width: 48, height: fittedRect.height)
                .contentShape(Rectangle())
                .position(x: lineX, y: fittedRect.midY)
                .allowsHitTesting(isZoomed)
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named("comparisonStage"))
                        .onChanged { value in
                            let normalized = (value.location.x - fittedRect.minX) / max(1, fittedRect.width)
                            splitPosition = max(0.0, min(1.0, Double(normalized)))
                        }
                )
            }
            .coordinateSpace(name: "comparisonStage")
        }
    }

    private func fittedVideoRect(in containerSize: CGSize) -> CGRect {
        let aspect = videoSize ?? CGSize(width: 16, height: 9)
        return AVMakeRect(aspectRatio: aspect, insideRect: CGRect(origin: .zero, size: containerSize))
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(0.6)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.ultraThinMaterial, in: Capsule())
            .foregroundStyle(.white)
    }
}
