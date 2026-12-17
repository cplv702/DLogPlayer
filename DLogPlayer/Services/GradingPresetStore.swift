import Foundation
import Combine

struct GradingPreset: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var createdAt: Date
    var settings: GradingSettings

    init(id: UUID = UUID(), name: String, createdAt: Date = Date(), settings: GradingSettings) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        // Store grading look without transient comparison toggles
        var clean = settings
        clean.isBypassed = false
        clean.isSplitScreenEnabled = false
        self.settings = clean
    }
}

@MainActor
final class GradingPresetStore: ObservableObject {
    @Published private(set) var presets: [GradingPreset] = []

    private static let lastSettingsKey = "com.dlogplayer.lastGradingSettings.v1"

    private var presetsFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("GradingPresets.json")
    }

    init() {
        ensureDirectory()
        loadPresets()
    }

    static func loadLastSettings() -> GradingSettings {
        guard let data = UserDefaults.standard.data(forKey: lastSettingsKey),
              let decoded = try? JSONDecoder().decode(GradingSettings.self, from: data) else {
            return GradingSettings()
        }
        return decoded
    }

    static func saveLastSettings(_ settings: GradingSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: lastSettingsKey)
        }
    }

    func savePreset(name: String, settings: GradingSettings) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = GradingPreset(name: trimmed, settings: settings)
        presets.insert(preset, at: 0)
        persistPresets()
    }

    func deletePreset(_ preset: GradingPreset) {
        presets.removeAll { $0.id == preset.id }
        persistPresets()
    }

    private func ensureDirectory() {
        let dir = presetsFileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    private func loadPresets() {
        guard let data = try? Data(contentsOf: presetsFileURL),
              let decoded = try? JSONDecoder().decode([GradingPreset].self, from: data) else {
            presets = []
            return
        }
        presets = decoded
    }

    private func persistPresets() {
        ensureDirectory()
        if let data = try? JSONEncoder().encode(presets) {
            try? data.write(to: presetsFileURL, options: .atomic)
        }
    }
}
