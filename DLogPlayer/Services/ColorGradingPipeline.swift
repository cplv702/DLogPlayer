import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import simd

struct HistogramData: Equatable {
    let r: [Float]
    let g: [Float]
    let b: [Float]
    let luma: [Float]
}

struct WaveformData: Equatable {
    /// Column-major normalized density [column][bin] (bin 0 = 0% black, binCount-1 = 100% white)
    let columns: [[Float]]
    let width: Int
    let bins: Int
}

final class ColorGradingPipeline: @unchecked Sendable {
    let metalDevice: MTLDevice
    let ciContext: CIContext

    private lazy var falseColorCubeData: Data = {
        Self.buildFalseColorCubeData(dimension: 33)
    }()

    init() {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal is required for real-time 10-bit LUT playback.")
        }
        self.metalDevice = device
        // Preserve raw Log / Rec.709 code values in 16-bit half-float RGBAh working format
        // without CoreImage prematurely linearizing or color-matching the Log input signal.
        self.ciContext = CIContext(
            mtlDevice: device,
            options: [
                .workingFormat: CIFormat.RGBAh,
                .workingColorSpace: NSNull(),
                .outputColorSpace: NSNull(),
                .cacheIntermediates: false
            ]
        )
    }

    func apply(
        to sourceImage: CIImage,
        settings: GradingSettings,
        conversionLUT: ParsedCubeLUT?,
        creativeLUT: ParsedCubeLUT?,
        showZebras: Bool = false,
        showFalseColor: Bool = false
    ) -> CIImage {
        if settings.isBypassed {
            var bypassed = sourceImage
            if showFalseColor {
                bypassed = applyFalseColorOverlay(to: bypassed, extent: bypassed.extent)
            }
            if showZebras {
                bypassed = applyZebraOverlay(to: bypassed, extent: bypassed.extent)
            }
            return bypassed
        }

        let extent = sourceImage.extent
        var current = sourceImage

        // 1. DJI / Sony Log -> Rec.709 Conversion LUT
        if let conversionLUT, settings.conversionIntensity > 0.001 {
            let converted = applyCubeLUT(conversionLUT, to: current)
            current = blend(from: current, to: converted, amount: settings.conversionIntensity)
        }

        // 2. Basic Color Grading (Exposure, Highlights/Shadows, Temp/Tint, Contrast/Saturation)
        if abs(settings.exposure) > 0.001 {
            current = applyExposure(settings.exposure, to: current)
        }

        if abs(settings.highlights) > 0.001 || abs(settings.shadows) > 0.001 {
            current = applyHighlightsAndShadows(
                highlights: settings.highlights,
                shadows: settings.shadows,
                to: current
            )
        }

        if abs(settings.temperature) > 0.001 || abs(settings.tint) > 0.001 {
            current = applyTemperatureAndTint(
                temperature: settings.temperature,
                tint: settings.tint,
                to: current
            )
        }

        if abs(settings.contrast - 1.0) > 0.001 || abs(settings.saturation - 1.0) > 0.001 {
            let controls = CIFilter.colorControls()
            controls.inputImage = current
            controls.contrast = Float(settings.contrast)
            controls.saturation = Float(settings.saturation)
            controls.brightness = 0.0
            if let out = controls.outputImage {
                current = out
            }
        }

        // 3. S-Curve Tone Adjustment
        if settings.hasActiveSCurveChanges {
            current = applyToneCurve(points: settings.sCurvePoints, to: current)
        }

        // 4. Creative 3D LUT
        if let creativeLUT, settings.creativeIntensity > 0.001 {
            let clampedInput = clampUnitRange(current)
            let styled = applyCubeLUT(creativeLUT, to: clampedInput)
            current = blend(from: current, to: styled, amount: settings.creativeIntensity)
        }

        // 4.5 Finishing (Sharpening & Vignette)
        if settings.sharpening > 0.001 {
            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = clampUnitRange(current)
            sharpen.sharpness = Float(settings.sharpening)
            sharpen.radius = 1.6
            if let out = sharpen.outputImage {
                current = out
            }
        }

        if settings.vignette > 0.001 {
            let vig = CIFilter.vignette()
            vig.inputImage = clampUnitRange(current)
            vig.intensity = Float(settings.vignette)
            vig.radius = Float(max(extent.width, extent.height) * 0.48)
            if let out = vig.outputImage {
                current = out
            }
        }

        current = clampUnitRange(current).cropped(to: extent)

        // 5. Before / After Split-Screen Wipe (Left = Original Log, Right = Graded)
        var output = current
        if settings.isSplitScreenEnabled {
            let clampedSplit = max(0.0, min(1.0, settings.splitPosition))
            if clampedSplit <= 0.001 {
                output = current
            } else if clampedSplit >= 0.999 {
                output = sourceImage
            } else {
                let splitX = extent.minX + extent.width * clampedSplit
                let rightRect = CGRect(
                    x: splitX,
                    y: extent.minY,
                    width: extent.maxX - splitX,
                    height: extent.height
                )
                let rightGraded = current.cropped(to: rightRect)
                output = rightGraded.composited(over: sourceImage)
            }
        }

        if showFalseColor {
            output = applyFalseColorOverlay(to: output, extent: extent)
        }

        if showZebras {
            output = applyZebraOverlay(to: output, extent: extent)
        }

        return output
    }

    func computeHistogram(from image: CIImage, binCount: Int = 64) -> HistogramData? {
        guard image.extent.width > 0, image.extent.height > 0, binCount > 0 else { return nil }

        // Downsample to ~192px wide for sub-millisecond GPU histogram updates during playback
        let targetWidth: CGFloat = 192
        let scale = min(1.0, targetWidth / image.extent.width)
        let sampled = scale < 0.99
            ? image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            : image

        let filter = CIFilter.areaHistogram()
        filter.inputImage = sampled
        filter.extent = sampled.extent
        filter.count = binCount
        filter.scale = 1.0
        guard let outputImage = filter.outputImage else { return nil }

        let bytesPerPixel = 4 * MemoryLayout<Float>.stride
        let rowBytes = binCount * bytesPerPixel
        var rawBytes = [UInt8](repeating: 0, count: rowBytes)

        rawBytes.withUnsafeMutableBytes { ptr in
            guard let baseAddress = ptr.baseAddress else { return }
            ciContext.render(
                outputImage,
                toBitmap: baseAddress,
                rowBytes: rowBytes,
                bounds: CGRect(x: 0, y: 0, width: binCount, height: 1),
                format: .RGBAf,
                colorSpace: nil
            )
        }

        let floats: [Float] = rawBytes.withUnsafeBytes { ptr in
            Array(ptr.bindMemory(to: Float.self))
        }
        guard floats.count >= binCount * 4 else { return nil }

        var r = [Float](repeating: 0, count: binCount)
        var g = [Float](repeating: 0, count: binCount)
        var b = [Float](repeating: 0, count: binCount)
        var luma = [Float](repeating: 0, count: binCount)
        var maxVal: Float = 1e-6

        for i in 0..<binCount {
            let rv = floats[i * 4 + 0]
            let gv = floats[i * 4 + 1]
            let bv = floats[i * 4 + 2]
            let lv = 0.2126 * rv + 0.7152 * gv + 0.0722 * bv
            r[i] = rv
            g[i] = gv
            b[i] = bv
            luma[i] = lv
            maxVal = max(maxVal, rv, gv, bv, lv)
        }

        // Normalize for display (cap extreme single-bin spikes gently so midtones remain readable)
        let normScale = 1.0 / maxVal
        for i in 0..<binCount {
            r[i] = min(1.0, r[i] * normScale)
            g[i] = min(1.0, g[i] * normScale)
            b[i] = min(1.0, b[i] * normScale)
            luma[i] = min(1.0, luma[i] * normScale)
        }

        return HistogramData(r: r, g: g, b: b, luma: luma)
    }

    func computeWaveform(from image: CIImage, width: Int = 72, bins: Int = 32) -> WaveformData? {
        guard image.extent.width > 0, image.extent.height > 0, width > 0, bins > 1 else { return nil }

        let sampleHeight = 40
        let scaleX = CGFloat(width) / image.extent.width
        let scaleY = CGFloat(sampleHeight) / image.extent.height
        let sampled = image
            .transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

        let rowBytes = width * 4
        var pixels = [UInt8](repeating: 0, count: rowBytes * sampleHeight)
        pixels.withUnsafeMutableBytes { ptr in
            guard let baseAddress = ptr.baseAddress else { return }
            ciContext.render(
                sampled,
                toBitmap: baseAddress,
                rowBytes: rowBytes,
                bounds: CGRect(x: 0, y: 0, width: width, height: sampleHeight),
                format: .RGBA8,
                colorSpace: nil
            )
        }

        var columns = Array(repeating: [Float](repeating: 0, count: bins), count: width)
        var maxCount: Float = 1.0

        for y in 0..<sampleHeight {
            let rowOffset = y * rowBytes
            for x in 0..<width {
                let idx = rowOffset + x * 4
                let r = Float(pixels[idx]) / 255.0
                let g = Float(pixels[idx + 1]) / 255.0
                let b = Float(pixels[idx + 2]) / 255.0
                let luma = max(0.0, min(1.0, 0.2126 * r + 0.7152 * g + 0.0722 * b))
                let bin = min(bins - 1, Int(luma * Float(bins - 1)))
                columns[x][bin] += 1.0
                if columns[x][bin] > maxCount {
                    maxCount = columns[x][bin]
                }
            }
        }

        // Boost visibility of sparse traces with sqrt compression
        let norm = 1.0 / max(1.0, maxCount * 0.55)
        for x in 0..<width {
            for b in 0..<bins {
                columns[x][b] = min(1.0, sqrtf(columns[x][b] * norm))
            }
        }

        return WaveformData(columns: columns, width: width, bins: bins)
    }

    func applyFalseColorOverlay(to image: CIImage, extent: CGRect) -> CIImage {
        let cube = CIFilter.colorCube()
        cube.inputImage = clampUnitRange(image)
        cube.cubeDimension = 33
        cube.cubeData = falseColorCubeData
        return cube.outputImage?.cropped(to: extent) ?? image
    }

    private static func buildFalseColorCubeData(dimension dim: Int) -> Data {
        var floats: [Float] = []
        floats.reserveCapacity(dim * dim * dim * 4)
        let denom = Float(dim - 1)

        for b in 0..<dim {
            let bf = Float(b) / denom
            for g in 0..<dim {
                let gf = Float(g) / denom
                for r in 0..<dim {
                    let rf = Float(r) / denom
                    let ire = 0.2126 * rf + 0.7152 * gf + 0.0722 * bf
                    let out: SIMD3<Float>
                    if ire < 0.03 {
                        out = SIMD3<Float>(0.55, 0.12, 0.85) // Crushed black (Purple)
                    } else if ire < 0.14 {
                        out = SIMD3<Float>(0.10, 0.30, 0.95) // Deep shadow (Blue)
                    } else if ire < 0.28 {
                        out = SIMD3<Float>(0.08, 0.75, 0.85) // Shadow/dark mid (Cyan)
                    } else if ire >= 0.38 && ire <= 0.45 {
                        out = SIMD3<Float>(0.15, 0.85, 0.25) // 18% Gray (~41% IRE, Green)
                    } else if ire >= 0.50 && ire <= 0.58 {
                        out = SIMD3<Float>(0.96, 0.48, 0.75) // Skin tone (~54% IRE, Pink)
                    } else if ire >= 0.78 && ire < 0.94 {
                        out = SIMD3<Float>(0.98, 0.85, 0.12) // High highlight (Yellow)
                    } else if ire >= 0.94 {
                        out = SIMD3<Float>(0.98, 0.12, 0.12) // Clipping (Red)
                    } else {
                        out = SIMD3<Float>(repeating: ire)    // Neutral luminance
                    }
                    floats.append(out.x)
                    floats.append(out.y)
                    floats.append(out.z)
                    floats.append(1.0)
                }
            }
        }
        return floats.withUnsafeBytes { Data($0) }
    }

    private func applyCubeLUT(_ lut: ParsedCubeLUT, to image: CIImage) -> CIImage {
        var input = image
        let dMin = lut.domainMin
        let dMax = lut.domainMax

        // Normalize non-standard [DOMAIN_MIN, DOMAIN_MAX] into [0, 1] for CIColorCube
        if dMin != SIMD3<Float>(0, 0, 0) || dMax != SIMD3<Float>(1, 1, 1) {
            let span = simd_max(dMax - dMin, SIMD3<Float>(repeating: 1e-5))
            let scale = 1.0 / span
            let bias = -dMin * scale

            let matrix = CIFilter.colorMatrix()
            matrix.inputImage = input
            matrix.rVector = CIVector(x: CGFloat(scale.x), y: 0, z: 0, w: 0)
            matrix.gVector = CIVector(x: 0, y: CGFloat(scale.y), z: 0, w: 0)
            matrix.bVector = CIVector(x: 0, y: 0, z: CGFloat(scale.z), w: 0)
            matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            matrix.biasVector = CIVector(x: CGFloat(bias.x), y: CGFloat(bias.y), z: CGFloat(bias.z), w: 0)
            if let normalized = matrix.outputImage {
                input = normalized
            }
        }

        input = clampUnitRange(input)

        let cube = CIFilter.colorCube()
        cube.inputImage = input
        cube.cubeDimension = Float(lut.dimension)
        cube.cubeData = lut.cubeData
        return cube.outputImage ?? image
    }

    private func applyExposure(_ ev: Double, to image: CIImage) -> CIImage {
        let toLinear = CIFilter.sRGBToneCurveToLinear()
        toLinear.inputImage = clampUnitRange(image)
        guard let linear = toLinear.outputImage else { return image }

        let exposureFilter = CIFilter.exposureAdjust()
        exposureFilter.inputImage = linear
        exposureFilter.ev = Float(ev)
        guard let adjusted = exposureFilter.outputImage else { return image }

        let toSRGB = CIFilter.linearToSRGBToneCurve()
        toSRGB.inputImage = adjusted
        return toSRGB.outputImage ?? image
    }

    private func applyHighlightsAndShadows(highlights: Double, shadows: Double, to image: CIImage) -> CIImage {
        var result = clampUnitRange(image)

        let hs = CIFilter.highlightShadowAdjust()
        hs.inputImage = result
        hs.shadowAmount = Float(shadows)
        // highlightAmount range is 0...1 (1.0 = neutral, lower recovers bright highlights)
        hs.highlightAmount = highlights < 0 ? Float(max(0.0, 1.0 + highlights)) : 1.0
        if let out = hs.outputImage {
            result = out
        }

        // If user boosts highlights (> 0), apply a gentle upper-tone lift
        if highlights > 0.001 {
            let lift = highlights * 0.14
            let tone = CIFilter.toneCurve()
            tone.inputImage = clampUnitRange(result)
            tone.point0 = CGPoint(x: 0.0, y: 0.0)
            tone.point1 = CGPoint(x: 0.25, y: 0.25)
            tone.point2 = CGPoint(x: 0.50, y: 0.50 + lift * 0.25)
            tone.point3 = CGPoint(x: 0.75, y: min(0.98, 0.75 + lift))
            tone.point4 = CGPoint(x: 1.0, y: 1.0)
            if let out = tone.outputImage {
                result = out
            }
        }

        return result
    }

    func applyZebraOverlay(to image: CIImage, extent: CGRect) -> CIImage {
        // Build clipping mask where Rec.709 luminance >= 0.96 (96%+ IRE)
        let lumaMaskFilter = CIFilter.colorMatrix()
        lumaMaskFilter.inputImage = clampUnitRange(image)
        let lumaGain = CIVector(x: 21.26, y: 71.52, z: 7.22, w: 0)
        lumaMaskFilter.rVector = lumaGain
        lumaMaskFilter.gVector = lumaGain
        lumaMaskFilter.bVector = lumaGain
        lumaMaskFilter.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        lumaMaskFilter.biasVector = CIVector(x: -96.0, y: -96.0, z: -96.0, w: 0)

        guard let rawMask = lumaMaskFilter.outputImage else { return image }
        let mask = clampUnitRange(rawMask).cropped(to: extent)

        // Diagonal warning stripes scaled cleanly to the video's resolution
        let stripeWidth = max(4.0, Float(extent.width / 160.0))
        let stripesFilter = CIFilter.stripesGenerator()
        stripesFilter.center = CGPoint(x: extent.midX, y: extent.midY)
        stripesFilter.color0 = CIColor(red: 0.98, green: 0.22, blue: 0.22, alpha: 0.78)
        stripesFilter.color1 = CIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.15)
        stripesFilter.width = stripeWidth
        stripesFilter.sharpness = 0.85

        guard let infiniteStripes = stripesFilter.outputImage else { return image }
        let rotatedStripes = infiniteStripes
            .transformed(by: CGAffineTransform(rotationAngle: .pi / 4.0))
            .cropped(to: extent)

        let blend = CIFilter.blendWithMask()
        blend.inputImage = rotatedStripes
        blend.backgroundImage = image
        blend.maskImage = mask
        return blend.outputImage?.cropped(to: extent) ?? image
    }

    private func applyTemperatureAndTint(temperature: Double, tint: Double, to image: CIImage) -> CIImage {
        let filter = CIFilter.temperatureAndTint()
        filter.inputImage = image
        // Positive temperature warms (neutral assumed cooler-than-target -> shifts toward warm)
        filter.neutral = CIVector(
            x: CGFloat(6500.0 + temperature * 2500.0),
            y: CGFloat(tint * 80.0)
        )
        filter.targetNeutral = CIVector(x: 6500.0, y: 0.0)
        return filter.outputImage ?? image
    }

    private func applyToneCurve(points: [CurvePoint], to image: CIImage) -> CIImage {
        guard points.count == 5 else { return image }
        let sorted = points.sorted { $0.x < $1.x }
        let toneCurve = CIFilter.toneCurve()
        toneCurve.inputImage = clampUnitRange(image)
        toneCurve.point0 = CGPoint(x: sorted[0].x, y: sorted[0].y)
        toneCurve.point1 = CGPoint(x: sorted[1].x, y: sorted[1].y)
        toneCurve.point2 = CGPoint(x: sorted[2].x, y: sorted[2].y)
        toneCurve.point3 = CGPoint(x: sorted[3].x, y: sorted[3].y)
        toneCurve.point4 = CGPoint(x: sorted[4].x, y: sorted[4].y)
        return toneCurve.outputImage ?? image
    }

    private func blend(from base: CIImage, to target: CIImage, amount: Double) -> CIImage {
        let t = max(0.0, min(1.0, amount))
        if t <= 0.001 { return base }
        if t >= 0.999 { return target }

        let dissolve = CIFilter.dissolveTransition()
        dissolve.inputImage = base
        dissolve.targetImage = target
        dissolve.time = Float(t)
        return dissolve.outputImage ?? target
    }

    private func clampUnitRange(_ image: CIImage) -> CIImage {
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = image
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 0)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        return clamp.outputImage ?? image
    }
}
