import SwiftUI
import AVFoundation

enum FrameGuidePreset: String, CaseIterable, Identifiable {
    case none = "Off"
    case ruleOfThirds = "Rule of Thirds"
    case vertical9x16 = "9:16 Vertical"
    case scope239 = "2.39:1 Scope"
    case portrait4x5 = "4:5 Social"

    var id: String { rawValue }

    var aspectRatio: CGSize? {
        switch self {
        case .none, .ruleOfThirds: return nil
        case .vertical9x16: return CGSize(width: 9, height: 16)
        case .scope239: return CGSize(width: 2.39, height: 1.0)
        case .portrait4x5: return CGSize(width: 4, height: 5)
        }
    }

    var shortLabel: String {
        switch self {
        case .none: return ""
        case .ruleOfThirds: return "3×3"
        case .vertical9x16: return "9:16"
        case .scope239: return "2.39:1"
        case .portrait4x5: return "4:5"
        }
    }
}

struct FrameGuidesOverlayView: View {
    let preset: FrameGuidePreset
    let videoSize: CGSize?

    var body: some View {
        GeometryReader { geo in
            let fitted = AVMakeRect(
                aspectRatio: videoSize ?? CGSize(width: 16, height: 9),
                insideRect: CGRect(origin: .zero, size: geo.size)
            )

            Canvas { context, _ in
                switch preset {
                case .none:
                    break
                case .ruleOfThirds:
                    var grid = Path()
                    for step in 1...2 {
                        let frac = CGFloat(step) / 3.0
                        let x = fitted.minX + fitted.width * frac
                        let y = fitted.minY + fitted.height * frac
                        grid.move(to: CGPoint(x: x, y: fitted.minY))
                        grid.addLine(to: CGPoint(x: x, y: fitted.maxY))
                        grid.move(to: CGPoint(x: fitted.minX, y: y))
                        grid.addLine(to: CGPoint(x: fitted.maxX, y: y))
                    }
                    context.stroke(grid, with: .color(.white.opacity(0.45)), lineWidth: 1)

                case .vertical9x16, .scope239, .portrait4x5:
                    guard let targetAspect = preset.aspectRatio else { return }
                    let cropRect = AVMakeRect(aspectRatio: targetAspect, insideRect: fitted)

                    // Dim regions outside the target aspect ratio within the video frame
                    var matte = Path()
                    matte.addRect(fitted)
                    matte.addRect(cropRect)
                    context.fill(matte, with: .color(.black.opacity(0.48)), style: FillStyle(eoFill: true))

                    let border = Path(cropRect)
                    context.stroke(border, with: .color(.white.opacity(0.85)), lineWidth: 1.2)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
