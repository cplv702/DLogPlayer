import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import simd

final class ColorGradingPipeline: @unchecked Sendable {
    let metalDevice: MTLDevice
    let ciContext: CIContext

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
        creativeLUT: ParsedCubeLUT?
    ) -> CIImage {
        if settings.isBypassed {
            return sourceImage
        }

        let extent = sourceImage.extent
        var current = sourceImage

        // 1. DJI D-Log / D-Log M -> Rec.709 Conversion LUT
        if let conversionLUT, settings.conversionIntensity > 0.001 {
            let converted = applyCubeLUT(conversionLUT, to: current)
            current = blend(from: current, to: converted, amount: settings.conversionIntensity)
        }

        // 2. Basic Color Grading (Exposure in linearized stops, Temperature/Tint, Contrast/Saturation)
        if abs(settings.exposure) > 0.001 {
            current = applyExposure(settings.exposure, to: current)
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

        current = clampUnitRange(current).cropped(to: extent)

        // 5. Before / After Split-Screen Wipe (Left = Original Log, Right = Graded)
        if settings.isSplitScreenEnabled {
            let clampedSplit = max(0.0, min(1.0, settings.splitPosition))
            if clampedSplit <= 0.001 {
                return current
            }
            if clampedSplit >= 0.999 {
                return sourceImage
            }
            let splitX = extent.minX + extent.width * clampedSplit
            let rightRect = CGRect(
                x: splitX,
                y: extent.minY,
                width: extent.maxX - splitX,
                height: extent.height
            )
            let rightGraded = current.cropped(to: rightRect)
            return rightGraded.composited(over: sourceImage)
        }

        return current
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
