import Foundation
import simd

enum CubeLUTError: LocalizedError {
    case unreadableFile
    case invalidHeader(String)
    case unsupportedDimension(Int)
    case incompleteData(expected: Int, actual: Int)

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            return "Could not read the .cube LUT file."
        case .invalidHeader(let detail):
            return "Invalid .cube header: \(detail)"
        case .unsupportedDimension(let size):
            return "Unsupported LUT dimension (\(size)). Supported 3D sizes are 2–128."
        case .incompleteData(let expected, let actual):
            return "LUT data is incomplete (expected \(expected) entries, found \(actual))."
        }
    }
}

enum CubeLUTParser {
    static func parse(url: URL) throws -> ParsedCubeLUT {
        guard let content = (try? String(contentsOf: url, encoding: .utf8))
                ?? (try? String(contentsOf: url, encoding: .ascii)) else {
            throw CubeLUTError.unreadableFile
        }
        return try parse(string: content, fallbackTitle: url.deletingPathExtension().lastPathComponent)
    }

    static func parse(string: String, fallbackTitle: String? = nil) throws -> ParsedCubeLUT {
        var title: String? = fallbackTitle
        var size3D: Int?
        var size1D: Int?
        var domainMin = SIMD3<Float>(0, 0, 0)
        var domainMax = SIMD3<Float>(1, 1, 1)
        var entries: [SIMD3<Float>] = []
        entries.reserveCapacity(33 * 33 * 33)

        let lines = string.components(separatedBy: .newlines)
        for rawLine in lines {
            let line = stripComment(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            let parts = line.split(whereSeparator: { $0.isWhitespace })
            guard let first = parts.first else { continue }
            let keyword = first.uppercased()

            switch keyword {
            case "TITLE":
                let rest = line.dropFirst(first.count)
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if !rest.isEmpty {
                    title = rest
                }
            case "LUT_3D_SIZE":
                guard parts.count >= 2, let n = Int(parts[1]) else {
                    throw CubeLUTError.invalidHeader("Malformed LUT_3D_SIZE")
                }
                guard (2...128).contains(n) else {
                    throw CubeLUTError.unsupportedDimension(n)
                }
                size3D = n
                entries.reserveCapacity(n * n * n)
            case "LUT_1D_SIZE":
                guard parts.count >= 2, let n = Int(parts[1]) else {
                    throw CubeLUTError.invalidHeader("Malformed LUT_1D_SIZE")
                }
                guard (2...65536).contains(n) else {
                    throw CubeLUTError.unsupportedDimension(n)
                }
                size1D = n
            case "DOMAIN_MIN":
                if parts.count >= 4,
                   let r = Float(parts[1]),
                   let g = Float(parts[2]),
                   let b = Float(parts[3]) {
                    domainMin = SIMD3<Float>(r, g, b)
                }
            case "DOMAIN_MAX":
                if parts.count >= 4,
                   let r = Float(parts[1]),
                   let g = Float(parts[2]),
                   let b = Float(parts[3]) {
                    domainMax = SIMD3<Float>(r, g, b)
                }
            case "LUT_1D_INPUT_RANGE", "LUT_3D_INPUT_RANGE":
                if parts.count >= 3, let minV = Float(parts[1]), let maxV = Float(parts[2]) {
                    domainMin = SIMD3<Float>(repeating: minV)
                    domainMax = SIMD3<Float>(repeating: maxV)
                }
            default:
                if parts.count >= 3,
                   let r = Float(parts[0]),
                   let g = Float(parts[1]),
                   let b = Float(parts[2]) {
                    entries.append(SIMD3<Float>(r, g, b))
                }
            }
        }

        if let n = size3D {
            let expected = n * n * n
            guard entries.count >= expected else {
                throw CubeLUTError.incompleteData(expected: expected, actual: entries.count)
            }
            let data = packRGBAFloat32(entries: entries.prefix(expected))
            return ParsedCubeLUT(
                title: title,
                dimension: n,
                domainMin: domainMin,
                domainMax: domainMax,
                cubeData: data
            )
        } else if let n1D = size1D {
            guard entries.count >= n1D else {
                throw CubeLUTError.incompleteData(expected: n1D, actual: entries.count)
            }
            // Convert 1D LUT to a 33x33x33 3D LUT for uniform CIColorCube evaluation
            let dim = 33
            var cube3D: [SIMD3<Float>] = []
            cube3D.reserveCapacity(dim * dim * dim)
            for bIdx in 0..<dim {
                let bOut = sample1D(entries: entries, count: n1D, channel: 2, t: Float(bIdx) / Float(dim - 1))
                for gIdx in 0..<dim {
                    let gOut = sample1D(entries: entries, count: n1D, channel: 1, t: Float(gIdx) / Float(dim - 1))
                    for rIdx in 0..<dim {
                        let rOut = sample1D(entries: entries, count: n1D, channel: 0, t: Float(rIdx) / Float(dim - 1))
                        cube3D.append(SIMD3<Float>(rOut, gOut, bOut))
                    }
                }
            }
            return ParsedCubeLUT(
                title: title,
                dimension: dim,
                domainMin: domainMin,
                domainMax: domainMax,
                cubeData: packRGBAFloat32(entries: cube3D[...])
            )
        } else {
            // Infer 3D size if header omitted LUT_3D_SIZE
            let count = entries.count
            let inferred = Int(round(pow(Double(count), 1.0 / 3.0)))
            if inferred >= 2 && inferred * inferred * inferred == count {
                return ParsedCubeLUT(
                    title: title,
                    dimension: inferred,
                    domainMin: domainMin,
                    domainMax: domainMax,
                    cubeData: packRGBAFloat32(entries: entries[...])
                )
            }
            throw CubeLUTError.invalidHeader("Missing LUT_3D_SIZE or LUT_1D_SIZE")
        }
    }

    static func packRGBAFloat32(entries: ArraySlice<SIMD3<Float>>) -> Data {
        var floats: [Float] = []
        floats.reserveCapacity(entries.count * 4)
        for rgb in entries {
            floats.append(rgb.x)
            floats.append(rgb.y)
            floats.append(rgb.z)
            floats.append(1.0)
        }
        return floats.withUnsafeBytes { Data($0) }
    }

    private static func sample1D(entries: [SIMD3<Float>], count: Int, channel: Int, t: Float) -> Float {
        let clamped = max(0, min(1, t))
        let pos = clamped * Float(count - 1)
        let lo = Int(floor(pos))
        let hi = min(count - 1, lo + 1)
        let frac = pos - Float(lo)
        let v0 = entries[lo][channel]
        let v1 = entries[hi][channel]
        return v0 + (v1 - v0) * frac
    }

    private static func stripComment(_ line: String) -> String {
        if let hashIndex = line.firstIndex(of: "#") {
            return String(line[..<hashIndex])
        }
        return line
    }
}
