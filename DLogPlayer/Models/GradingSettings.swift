import Foundation

struct CurvePoint: Identifiable, Equatable, Codable {
    let id: Int
    var x: Double
    var y: Double

    static let defaultPoints: [CurvePoint] = [
        CurvePoint(id: 0, x: 0.00, y: 0.00),
        CurvePoint(id: 1, x: 0.25, y: 0.25),
        CurvePoint(id: 2, x: 0.50, y: 0.50),
        CurvePoint(id: 3, x: 0.75, y: 0.75),
        CurvePoint(id: 4, x: 1.00, y: 1.00)
    ]
}

enum SCurvePreset: String, CaseIterable, Identifiable {
    case linear = "Linear"
    case soft = "Soft S"
    case medium = "Medium S"
    case punchy = "Punchy S"
    case filmicMatte = "Filmic Matte"

    var id: String { rawValue }

    var points: [CurvePoint] {
        switch self {
        case .linear:
            return CurvePoint.defaultPoints
        case .soft:
            return [
                CurvePoint(id: 0, x: 0.00, y: 0.00),
                CurvePoint(id: 1, x: 0.25, y: 0.22),
                CurvePoint(id: 2, x: 0.50, y: 0.50),
                CurvePoint(id: 3, x: 0.75, y: 0.78),
                CurvePoint(id: 4, x: 1.00, y: 1.00)
            ]
        case .medium:
            return [
                CurvePoint(id: 0, x: 0.00, y: 0.00),
                CurvePoint(id: 1, x: 0.25, y: 0.18),
                CurvePoint(id: 2, x: 0.50, y: 0.50),
                CurvePoint(id: 3, x: 0.75, y: 0.82),
                CurvePoint(id: 4, x: 1.00, y: 1.00)
            ]
        case .punchy:
            return [
                CurvePoint(id: 0, x: 0.00, y: 0.00),
                CurvePoint(id: 1, x: 0.25, y: 0.14),
                CurvePoint(id: 2, x: 0.50, y: 0.51),
                CurvePoint(id: 3, x: 0.75, y: 0.86),
                CurvePoint(id: 4, x: 1.00, y: 1.00)
            ]
        case .filmicMatte:
            return [
                CurvePoint(id: 0, x: 0.00, y: 0.05),
                CurvePoint(id: 1, x: 0.25, y: 0.20),
                CurvePoint(id: 2, x: 0.50, y: 0.51),
                CurvePoint(id: 3, x: 0.75, y: 0.81),
                CurvePoint(id: 4, x: 1.00, y: 0.96)
            ]
        }
    }
}

struct GradingSettings: Equatable, Codable {
    // 709 Conversion Stage
    var selectedConversionLUTId: String? = "builtin.dji_official_dlogm_to_709"
    var conversionIntensity: Double = 1.0

    // Basic Color Controls
    var exposure: Double = 0.0          // -2.0 ... +2.0 EV
    var highlights: Double = 0.0        // -1.0 (Recover) ... +1.0 (Boost)
    var shadows: Double = 0.0           // -1.0 (Deepen) ... +1.0 (Lift)
    var contrast: Double = 1.0          // 0.5 ... 1.5
    var saturation: Double = 1.0        // 0.0 ... 2.0
    var temperature: Double = 0.0       // -1.0 (Cool) ... +1.0 (Warm)
    var tint: Double = 0.0              // -1.0 (Green) ... +1.0 (Magenta)
    var sharpening: Double = 0.0        // 0.0 ... 1.5
    var vignette: Double = 0.0          // 0.0 ... 1.5
    var anamorphicSqueeze: Double = 1.0 // 1.0, 1.33, 1.5, 2.0

    // S-Curve
    var sCurvePoints: [CurvePoint] = CurvePoint.defaultPoints
    var isSCurveEnabled: Bool = true

    // Creative LUT Stage
    var selectedCreativeLUTId: String? = nil
    var creativeIntensity: Double = 0.85

    // Comparison
    var isBypassed: Bool = false
    var isSplitScreenEnabled: Bool = false
    var splitPosition: Double = 0.5     // 0.0 ... 1.0 (Left = Original, Right = Graded)

    var hasConversionLUT: Bool {
        selectedConversionLUTId != nil && conversionIntensity > 0.001
    }

    var hasCreativeLUT: Bool {
        selectedCreativeLUTId != nil && creativeIntensity > 0.001
    }

    var hasColorAdjustments: Bool {
        abs(exposure) > 0.005
            || abs(highlights) > 0.005
            || abs(shadows) > 0.005
            || abs(contrast - 1.0) > 0.005
            || abs(saturation - 1.0) > 0.005
            || abs(temperature) > 0.005
            || abs(tint) > 0.005
            || sharpening > 0.005
            || vignette > 0.005
    }

    var hasActiveSCurveChanges: Bool {
        guard isSCurveEnabled else { return false }
        for (current, def) in zip(sCurvePoints, CurvePoint.defaultPoints) {
            if abs(current.x - def.x) > 0.001 || abs(current.y - def.y) > 0.001 {
                return true
            }
        }
        return false
    }

    mutating func resetColorControls() {
        exposure = 0.0
        highlights = 0.0
        shadows = 0.0
        contrast = 1.0
        saturation = 1.0
        temperature = 0.0
        tint = 0.0
        sharpening = 0.0
        vignette = 0.0
    }

    mutating func resetSCurve() {
        sCurvePoints = CurvePoint.defaultPoints
    }

    mutating func resetAll() {
        selectedConversionLUTId = "builtin.dji_official_dlogm_to_709"
        conversionIntensity = 1.0
        resetColorControls()
        anamorphicSqueeze = 1.0
        resetSCurve()
        isSCurveEnabled = true
        selectedCreativeLUTId = nil
        creativeIntensity = 0.85
        isBypassed = false
    }
}
