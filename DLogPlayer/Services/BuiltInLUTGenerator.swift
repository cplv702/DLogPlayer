import Foundation
import simd

enum BuiltInLUTGenerator {
    static let builtInConversionItems: [LUTItem] = [
        LUTItem(
            id: "builtin.dji_official_dlogm_to_709",
            name: "DJI Mini 4 Pro D-Log M → Rec.709",
            subtitle: "Official DJI D-Log M 33³ .cube",
            category: .conversion709,
            source: .builtIn(id: "builtin.dji_official_dlogm_to_709"),
            dimension: 33
        ),
        LUTItem(
            id: "builtin.dlogm_to_709",
            name: "DJI D-Log M → Rec.709 (Curve)",
            subtitle: "10-bit Mavic / Air / Mini / Osmo Curve",
            category: .conversion709,
            source: .builtIn(id: "builtin.dlogm_to_709"),
            dimension: 33
        ),
        LUTItem(
            id: "builtin.dlog_to_709",
            name: "DJI D-Log → Rec.709",
            subtitle: "Official D-Log OETF + D-Gamut Matrix",
            category: .conversion709,
            source: .builtIn(id: "builtin.dlog_to_709"),
            dimension: 33
        ),
        LUTItem(
            id: "builtin.slog3_sgamut3cine_to_709",
            name: "Sony S-Log3 / S-Gamut3.Cine → Rec.709",
            subtitle: "Cinema Gamut (FX3 / FX6 / A7S III / Alpha)",
            category: .conversion709,
            source: .builtIn(id: "builtin.slog3_sgamut3cine_to_709"),
            dimension: 33
        ),
        LUTItem(
            id: "builtin.slog3_sgamut3_to_709",
            name: "Sony S-Log3 / S-Gamut3 → Rec.709",
            subtitle: "Official S-Log3 OETF + Wide S-Gamut3 Matrix",
            category: .conversion709,
            source: .builtIn(id: "builtin.slog3_sgamut3_to_709"),
            dimension: 33
        ),
        LUTItem(
            id: "builtin.slog2_sgamut_to_709",
            name: "Sony S-Log2 / S-Gamut → Rec.709",
            subtitle: "Official S-Log2 OETF + S-Gamut Matrix",
            category: .conversion709,
            source: .builtIn(id: "builtin.slog2_sgamut_to_709"),
            dimension: 33
        )
    ]

    static let builtInCreativeItems: [LUTItem] = [
        LUTItem(
            id: "builtin.creative.cinematic_10",
            name: "Cinematic 10",
            subtitle: "Bundled 17³ creative look .cube",
            category: .creative,
            source: .builtIn(id: "builtin.creative.cinematic_10"),
            dimension: 17
        ),
        LUTItem(
            id: "builtin.creative.cinema_warm",
            name: "Cinema Golden",
            subtitle: "Warm highlights & soft shadow roll-off",
            category: .creative,
            source: .builtIn(id: "builtin.creative.cinema_warm"),
            dimension: 33
        ),
        LUTItem(
            id: "builtin.creative.teal_orange",
            name: "Aerial Teal & Orange",
            subtitle: "Cool slate shadows & warm sun highlights",
            category: .creative,
            source: .builtIn(id: "builtin.creative.teal_orange"),
            dimension: 33
        ),
        LUTItem(
            id: "builtin.creative.nordic_crisp",
            name: "Nordic Crisp",
            subtitle: "Clean cool tones & restrained greens",
            category: .creative,
            source: .builtIn(id: "builtin.creative.nordic_crisp"),
            dimension: 33
        ),
        LUTItem(
            id: "builtin.creative.kodak_film",
            name: "2383 Film Print",
            subtitle: "Rich film contrast & classic color density",
            category: .creative,
            source: .builtIn(id: "builtin.creative.kodak_film"),
            dimension: 33
        )
    ]

    /// Exact D-Gamut -> Rec.709 3x3 matrix computed from DJI's published CIE 1931 primaries:
    /// D-Gamut: R(0.71, 0.31), G(0.21, 0.88), B(0.09, -0.08), D65(0.3127, 0.3290)
    /// Rec.709: R(0.64, 0.33), G(0.30, 0.60), B(0.15, 0.06), D65(0.3127, 0.3290)
    private static let dGamutToRec709Matrix: simd_float3x3 = {
        let mDGamut = rgbToXYZMatrix(rx: 0.71, ry: 0.31, gx: 0.21, gy: 0.88, bx: 0.09, by: -0.08, wx: 0.3127, wy: 0.3290)
        let mRec709 = rgbToXYZMatrix(rx: 0.64, ry: 0.33, gx: 0.30, gy: 0.60, bx: 0.15, by: 0.06, wx: 0.3127, wy: 0.3290)
        return mRec709.inverse * mDGamut
    }()

    /// Exact S-Gamut / S-Gamut3 -> Rec.709 3x3 matrix from Sony's published CIE 1931 primaries:
    /// S-Gamut / S-Gamut3: R(0.730, 0.280), G(0.140, 0.855), B(0.100, -0.050), D65(0.3127, 0.3290)
    private static let sGamutToRec709Matrix: simd_float3x3 = {
        let mSGamut = rgbToXYZMatrix(rx: 0.730, ry: 0.280, gx: 0.140, gy: 0.855, bx: 0.100, by: -0.050, wx: 0.3127, wy: 0.3290)
        let mRec709 = rgbToXYZMatrix(rx: 0.64, ry: 0.33, gx: 0.30, gy: 0.60, bx: 0.15, by: 0.06, wx: 0.3127, wy: 0.3290)
        return mRec709.inverse * mSGamut
    }()

    /// Exact S-Gamut3.Cine -> Rec.709 3x3 matrix from Sony's published CIE 1931 primaries:
    /// S-Gamut3.Cine: R(0.766, 0.275), G(0.225, 0.800), B(0.089, -0.087), D65(0.3127, 0.3290)
    private static let sGamut3CineToRec709Matrix: simd_float3x3 = {
        let mCine = rgbToXYZMatrix(rx: 0.766, ry: 0.275, gx: 0.225, gy: 0.800, bx: 0.089, by: -0.087, wx: 0.3127, wy: 0.3290)
        let mRec709 = rgbToXYZMatrix(rx: 0.64, ry: 0.33, gx: 0.30, gy: 0.60, bx: 0.15, by: 0.06, wx: 0.3127, wy: 0.3290)
        return mRec709.inverse * mCine
    }()

    static func generateLUT(id: String) -> ParsedCubeLUT? {
        if id == "builtin.dji_official_dlogm_to_709" {
            if let url = Bundle.main.url(forResource: "DJI_DLogM_to_Rec709", withExtension: "cube"),
               let parsed = try? CubeLUTParser.parse(url: url) {
                return parsed
            }
        } else if id == "builtin.creative.cinematic_10" {
            if let url = Bundle.main.url(forResource: "Cinematic_10", withExtension: "cube"),
               let parsed = try? CubeLUTParser.parse(url: url) {
                return parsed
            }
        }

        let dim = 33
        let transform: (SIMD3<Float>) -> SIMD3<Float>

        switch id {
        case "builtin.dji_official_dlogm_to_709", "builtin.dlogm_to_709":
            transform = dLogMToRec709
        case "builtin.dlog_to_709":
            transform = dLogToRec709
        case "builtin.slog3_sgamut3cine_to_709":
            transform = sLog3SGamut3CineToRec709
        case "builtin.slog3_sgamut3_to_709":
            transform = sLog3SGamut3ToRec709
        case "builtin.slog2_sgamut_to_709":
            transform = sLog2SGamutToRec709
        case "builtin.creative.cinema_warm":
            transform = creativeCinemaWarm
        case "builtin.creative.teal_orange":
            transform = creativeTealOrange
        case "builtin.creative.nordic_crisp":
            transform = creativeNordicCrisp
        case "builtin.creative.kodak_film":
            transform = creativeKodakFilm
        default:
            return nil
        }

        var entries: [SIMD3<Float>] = []
        entries.reserveCapacity(dim * dim * dim)
        let denom = Float(dim - 1)

        // CIColorCube order: R fastest, then G, then B
        for b in 0..<dim {
            let bf = Float(b) / denom
            for g in 0..<dim {
                let gf = Float(g) / denom
                for r in 0..<dim {
                    let rf = Float(r) / denom
                    let out = simd_clamp(transform(SIMD3<Float>(rf, gf, bf)), SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1))
                    entries.append(out)
                }
            }
        }

        return ParsedCubeLUT(
            title: id,
            dimension: dim,
            domainMin: SIMD3<Float>(0, 0, 0),
            domainMax: SIMD3<Float>(1, 1, 1),
            cubeData: CubeLUTParser.packRGBAFloat32(entries: entries[...])
        )
    }

    // MARK: - DJI D-Log -> Rec.709 (Official Whitepaper Transfer + D-Gamut Matrix)

    private static func dLogToRec709(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        let linearDGamut = SIMD3<Float>(
            dLogInverseOETF(rgb.x),
            dLogInverseOETF(rgb.y),
            dLogInverseOETF(rgb.z)
        )

        var linear709 = dGamutToRec709Matrix * linearDGamut
        // Desaturate out-of-gamut negative lobes smoothly toward Rec.709 luminance
        linear709 = softGamutClip(linear709)

        // Extended Reinhard highlight roll-off (maps 7+ stops of D-Log headroom smoothly into [0, 1])
        let whitePoint: Float = 7.5
        let invW2 = 1.0 / (whitePoint * whitePoint)
        let toneMapped = SIMD3<Float>(
            rolloff(linear709.x, invW2: invW2),
            rolloff(linear709.y, invW2: invW2),
            rolloff(linear709.z, invW2: invW2)
        )

        return SIMD3<Float>(
            rec709OETF(toneMapped.x),
            rec709OETF(toneMapped.y),
            rec709OETF(toneMapped.z)
        )
    }

    private static func dLogInverseOETF(_ v: Float) -> Float {
        if v <= 0.14 {
            return max(0.0, (v - 0.0929) / 6.025)
        } else {
            return max(0.0, (powf(10.0, (v - 0.584555) / 0.256663) - 0.0108) / 0.9892)
        }
    }

    // MARK: - DJI D-Log M -> Rec.709 (Empirical 10-bit Log-M Recovery)

    private static func dLogMToRec709(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        // D-Log M encodes 10-bit mild log with raised black toe (~0.062) and compressed highlight shoulder (~0.957).
        // Map normalized log range into ~3.2x linear headroom so 18% gray (~0.39) lands near 0.41 Rec.709
        // and peak highlights roll smoothly all the way to 1.0 white.
        func decodeLogMChannel(_ x: Float) -> Float {
            let norm = max(0.0, min(1.0, (x - 0.062) / 0.895))
            return ((powf(10.0, norm * 1.65) - 1.0) / (powf(10.0, 1.65) - 1.0)) * 3.2
        }

        let lin = SIMD3<Float>(
            decodeLogMChannel(rgb.x),
            decodeLogMChannel(rgb.y),
            decodeLogMChannel(rgb.z)
        )

        // D-Log M uses wider-than-709 chroma compression; restore natural saturation
        let luma = dot(lin, SIMD3<Float>(0.2126, 0.7152, 0.0722))
        let satGain: Float = 1.32
        var saturated = SIMD3<Float>(repeating: luma) + (lin - SIMD3<Float>(repeating: luma)) * satGain
        saturated = simd_max(saturated, SIMD3<Float>(repeating: 0.0))

        // Highlight roll-off (whitePoint = 3.2 -> maps peak 3.2 cleanly to 1.0) and Rec.709 OETF
        let invW2: Float = 1.0 / (3.2 * 3.2)
        let rolled = SIMD3<Float>(
            rolloff(saturated.x, invW2: invW2),
            rolloff(saturated.y, invW2: invW2),
            rolloff(saturated.z, invW2: invW2)
        )

        return SIMD3<Float>(
            rec709OETF(rolled.x),
            rec709OETF(rolled.y),
            rec709OETF(rolled.z)
        )
    }

    // MARK: - Sony S-Log3 / S-Log2 -> Rec.709 (Official Whitepaper Curves & Primaries)

    private static func sLog3SGamut3CineToRec709(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        sonyLogToRec709(rgb, inverseOETF: sLog3InverseOETF, matrix: sGamut3CineToRec709Matrix)
    }

    private static func sLog3SGamut3ToRec709(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        sonyLogToRec709(rgb, inverseOETF: sLog3InverseOETF, matrix: sGamutToRec709Matrix)
    }

    private static func sLog2SGamutToRec709(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        sonyLogToRec709(rgb, inverseOETF: sLog2InverseOETF, matrix: sGamutToRec709Matrix)
    }

    private static func sonyLogToRec709(
        _ rgb: SIMD3<Float>,
        inverseOETF: (Float) -> Float,
        matrix: simd_float3x3
    ) -> SIMD3<Float> {
        let linearSony = SIMD3<Float>(
            inverseOETF(rgb.x),
            inverseOETF(rgb.y),
            inverseOETF(rgb.z)
        )

        var linear709 = matrix * linearSony
        linear709 = softGamutClip(linear709)

        // Exposure balance + smooth extended-Reinhard shoulder for 13-15 stops into SDR Rec.709
        let exposureGain: Float = 1.18
        let invW2: Float = 1.0 / (8.0 * 8.0)
        let toneMapped = SIMD3<Float>(
            rolloff(linear709.x * exposureGain, invW2: invW2),
            rolloff(linear709.y * exposureGain, invW2: invW2),
            rolloff(linear709.z * exposureGain, invW2: invW2)
        )

        return SIMD3<Float>(
            rec709OETF(toneMapped.x),
            rec709OETF(toneMapped.y),
            rec709OETF(toneMapped.z)
        )
    }

    private static func sLog3InverseOETF(_ v: Float) -> Float {
        let threshold: Float = 171.2102946929 / 1023.0
        if v >= threshold {
            return max(0.0, powf(10.0, (v * 1023.0 - 420.0) / 261.5) * (0.18 + 0.01) - 0.01)
        } else {
            return max(0.0, (v * 1023.0 - 95.0) * 0.01125000 / (171.2102946929 - 95.0))
        }
    }

    private static func sLog2InverseOETF(_ v: Float) -> Float {
        let threshold: Float = 0.030001222851889303
        if v >= threshold {
            return max(0.0, (powf(10.0, (v - 0.616596 - 0.03) / 0.432699) - 0.037584) * (219.0 / 155.0) * 0.9)
        } else {
            return max(0.0, (v - 0.03) / 3.53881278538813 * 0.9)
        }
    }

    // MARK: - Creative LUTs

    private static func creativeCinemaWarm(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        let luma = rec709Luma(rgb)
        // Subtle S-curve contrast
        let contrasted = sCurve(rgb, strength: 0.16)
        // Cool teal nudge in shadows, warm golden highlights
        let shadowWeight = powf(1.0 - luma, 2.0)
        let highlightWeight = powf(luma, 1.4)
        var out = contrasted
        out += SIMD3<Float>(-0.025, 0.005, 0.030) * shadowWeight
        out += SIMD3<Float>(0.055, 0.020, -0.045) * highlightWeight
        return adjustSaturation(out, factor: 1.06)
    }

    private static func creativeTealOrange(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        let luma = rec709Luma(rgb)
        let contrasted = sCurve(rgb, strength: 0.22)
        let shadowWeight = powf(1.0 - luma, 1.8)
        let midHighlightWeight = sinf(luma * .pi) * 0.7 + powf(luma, 1.5) * 0.3

        var out = contrasted
        out += SIMD3<Float>(-0.065, 0.015, 0.065) * shadowWeight
        out += SIMD3<Float>(0.075, 0.018, -0.070) * midHighlightWeight
        return adjustSaturation(out, factor: 1.12)
    }

    private static func creativeNordicCrisp(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        let luma = rec709Luma(rgb)
        let contrasted = sCurve(rgb, strength: 0.18)
        // Tame oversaturated greens slightly for landscapes and cool highlights
        let greenDominance = max(0.0, contrasted.y - max(contrasted.x, contrasted.z))
        var out = contrasted
        out.y -= greenDominance * 0.18
        out += SIMD3<Float>(-0.02, 0.005, 0.035) * (0.4 + 0.6 * luma)
        return adjustSaturation(out, factor: 0.90)
    }

    private static func creativeKodakFilm(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        let luma = rec709Luma(rgb)
        // Classic print curve with slight toe lift
        var out = sCurve(rgb, strength: 0.28)
        out = out * 0.95 + SIMD3<Float>(0.025, 0.022, 0.028)
        // Warm skin/midtones, deep cyan-blue skies
        let highlightWeight = powf(luma, 1.6)
        let shadowWeight = powf(1.0 - luma, 2.2)
        out += SIMD3<Float>(0.035, 0.018, -0.028) * highlightWeight
        out += SIMD3<Float>(-0.015, 0.008, 0.022) * shadowWeight
        return adjustSaturation(out, factor: 1.10)
    }

    // MARK: - Math Helpers

    private static func rec709OETF(_ l: Float) -> Float {
        let clamped = max(0.0, min(1.0, l))
        if clamped < 0.018 {
            return 4.5 * clamped
        } else {
            return 1.099 * powf(clamped, 0.45) - 0.099
        }
    }

    private static func rolloff(_ l: Float, invW2: Float) -> Float {
        let x = max(0.0, l)
        return (x * (1.0 + x * invW2)) / (1.0 + x)
    }

    private static func softGamutClip(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        let luma = dot(rgb, SIMD3<Float>(0.2126, 0.7152, 0.0722))
        let minC = min(rgb.x, min(rgb.y, rgb.z))
        if minC < 0.0 && luma > 0.0 {
            let scale = luma / (luma - minC)
            return SIMD3<Float>(repeating: luma) + (rgb - SIMD3<Float>(repeating: luma)) * scale
        }
        return simd_max(rgb, SIMD3<Float>(repeating: 0.0))
    }

    private static func rec709Luma(_ rgb: SIMD3<Float>) -> Float {
        dot(rgb, SIMD3<Float>(0.2126, 0.7152, 0.0722))
    }

    private static func sCurve(_ rgb: SIMD3<Float>, strength: Float) -> SIMD3<Float> {
        func curve(_ v: Float) -> Float {
            let x = max(0.0, min(1.0, v))
            let smooth = x * x * (3.0 - 2.0 * x)
            return x * (1.0 - strength) + smooth * strength
        }
        return SIMD3<Float>(curve(rgb.x), curve(rgb.y), curve(rgb.z))
    }

    private static func adjustSaturation(_ rgb: SIMD3<Float>, factor: Float) -> SIMD3<Float> {
        let luma = rec709Luma(rgb)
        return SIMD3<Float>(repeating: luma) + (rgb - SIMD3<Float>(repeating: luma)) * factor
    }

    private static func rgbToXYZMatrix(
        rx: Float, ry: Float,
        gx: Float, gy: Float,
        bx: Float, by: Float,
        wx: Float, wy: Float
    ) -> simd_float3x3 {
        func xyToXYZ(_ x: Float, _ y: Float) -> SIMD3<Float> {
            SIMD3<Float>(x / y, 1.0, (1.0 - x - y) / y)
        }
        let colR = xyToXYZ(rx, ry)
        let colG = xyToXYZ(gx, gy)
        let colB = xyToXYZ(bx, by)
        let white = xyToXYZ(wx, wy)
        let primaries = simd_float3x3(columns: (colR, colG, colB))
        let s = primaries.inverse * white
        return simd_float3x3(columns: (colR * s.x, colG * s.y, colB * s.z))
    }
}
