import Foundation

enum LUTCategory: String, Codable, CaseIterable, Identifiable {
    case conversion709 = "709"
    case creative = "Creative"

    var id: String { rawValue }
}

enum LUTSource: Equatable, Hashable, Codable {
    case builtIn(id: String)
    case customFile(filename: String)
}

struct LUTItem: Identifiable, Equatable, Hashable, Codable {
    let id: String
    var name: String
    var subtitle: String
    var category: LUTCategory
    var source: LUTSource
    var dimension: Int

    var isBuiltIn: Bool {
        if case .builtIn = source { return true }
        return false
    }
}

struct ParsedCubeLUT {
    let title: String?
    let dimension: Int
    let domainMin: SIMD3<Float>
    let domainMax: SIMD3<Float>
    /// RGBA Float32 cube data ordered with R changing fastest, then G, then B (compatible with CIColorCube).
    let cubeData: Data
}
