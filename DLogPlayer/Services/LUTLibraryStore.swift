import Foundation
import Combine

@MainActor
final class LUTLibraryStore: ObservableObject {
    @Published private(set) var conversionLUTs: [LUTItem] = []
    @Published private(set) var creativeLUTs: [LUTItem] = []
    @Published var lastErrorMessage: String?

    private var parsedCache: [String: ParsedCubeLUT] = [:]
    private let fileManager = FileManager.default

    private var customLUTsRoot: URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("CustomLUTs", isDirectory: true)
    }

    init() {
        ensureDirectories()
        reloadLibrary()
    }

    func reloadLibrary() {
        let builtIn709 = BuiltInLUTGenerator.builtInConversionItems
        let builtInCreative = BuiltInLUTGenerator.builtInCreativeItems

        let custom709 = loadCustomItems(for: .conversion709)
        let customCreative = loadCustomItems(for: .creative)

        conversionLUTs = builtIn709 + custom709
        creativeLUTs = builtInCreative + customCreative
    }

    func lutItem(for id: String?) -> LUTItem? {
        guard let id else { return nil }
        return conversionLUTs.first(where: { $0.id == id })
            ?? creativeLUTs.first(where: { $0.id == id })
    }

    func parsedLUT(for id: String?) -> ParsedCubeLUT? {
        guard let id, let item = lutItem(for: id) else { return nil }
        if let cached = parsedCache[id] {
            return cached
        }

        let parsed: ParsedCubeLUT?
        switch item.source {
        case .builtIn(let builtInID):
            parsed = BuiltInLUTGenerator.generateLUT(id: builtInID)
        case .customFile(let filename):
            let fileURL = directory(for: item.category).appendingPathComponent(filename)
            parsed = try? CubeLUTParser.parse(url: fileURL)
        }

        if let parsed {
            parsedCache[id] = parsed
        }
        return parsed
    }

    @discardableResult
    func importCubeLUT(from sourceURL: URL, category: LUTCategory) throws -> LUTItem {
        let didStartScope = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didStartScope {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let parsed = try CubeLUTParser.parse(url: sourceURL)
        ensureDirectories()

        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let sanitized = baseName.replacingOccurrences(of: "/", with: "-")
        let uniqueFilename = "\(UUID().uuidString.prefix(8))_\(sanitized).cube"
        let destURL = directory(for: category).appendingPathComponent(uniqueFilename)

        try fileManager.copyItem(at: sourceURL, to: destURL)

        let id = "custom.\(category.rawValue.lowercased()).\(uniqueFilename)"
        let item = LUTItem(
            id: id,
            name: parsed.title ?? baseName,
            subtitle: "Custom \(parsed.dimension)³ .cube",
            category: category,
            source: .customFile(filename: uniqueFilename),
            dimension: parsed.dimension
        )
        parsedCache[id] = parsed
        reloadLibrary()
        return item
    }

    func deleteCustomLUT(_ item: LUTItem) {
        guard case .customFile(let filename) = item.source else { return }
        let fileURL = directory(for: item.category).appendingPathComponent(filename)
        try? fileManager.removeItem(at: fileURL)
        parsedCache.removeValue(forKey: item.id)
        reloadLibrary()
    }

    private func directory(for category: LUTCategory) -> URL {
        customLUTsRoot.appendingPathComponent(category.rawValue, isDirectory: true)
    }

    private func ensureDirectories() {
        for category in LUTCategory.allCases {
            let dir = directory(for: category)
            if !fileManager.fileExists(atPath: dir.path) {
                try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
    }

    private func loadCustomItems(for category: LUTCategory) -> [LUTItem] {
        let dir = directory(for: category)
        guard let urls = try? fileManager.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return urls
            .filter { $0.pathExtension.lowercased() == "cube" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url in
                guard let parsed = try? CubeLUTParser.parse(url: url) else { return nil }
                let filename = url.lastPathComponent
                let cleanTitle = parsed.title ?? stripUUIDPrefix(url.deletingPathExtension().lastPathComponent)
                let id = "custom.\(category.rawValue.lowercased()).\(filename)"
                parsedCache[id] = parsed
                return LUTItem(
                    id: id,
                    name: cleanTitle,
                    subtitle: "Custom \(parsed.dimension)³ .cube",
                    category: category,
                    source: .customFile(filename: filename),
                    dimension: parsed.dimension
                )
            }
    }

    private func stripUUIDPrefix(_ name: String) -> String {
        if let idx = name.firstIndex(of: "_"), name.distance(from: name.startIndex, to: idx) == 8 {
            return String(name[name.index(after: idx)...])
        }
        return name
    }
}
