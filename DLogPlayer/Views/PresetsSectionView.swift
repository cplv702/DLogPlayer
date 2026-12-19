import SwiftUI

struct PresetsSectionView: View {
    @Binding var settings: GradingSettings
    @ObservedObject var presetStore: GradingPresetStore
    @ObservedObject var lutStore: LUTLibraryStore

    @State private var newPresetName = ""
    @State private var isShowingSavePrompt = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Saved Looks")
                        .font(.subheadline.weight(.semibold))
                    Text("Last grade auto-saves automatically")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    newPresetName = suggestedName()
                    isShowingSavePrompt = true
                } label: {
                    Label("Save Look", systemImage: "bookmark.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.blue.opacity(0.20), in: Capsule())
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
            }

            if presetStore.presets.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bookmark.slash")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("No saved looks yet")
                        .font(.subheadline.weight(.medium))
                    Text("Tap Save Look to store your 709 LUT, Creative LUT, Color, and S-Curve combination.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .padding(.horizontal, 12)
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
            } else {
                VStack(spacing: 8) {
                    ForEach(presetStore.presets) { preset in
                        let isActive = isCurrentSettings(preset.settings)
                        HStack(spacing: 10) {
                            Button {
                                HapticFeedback.selection()
                                applyPreset(preset)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: isActive ? "checkmark.circle.fill" : "bookmark.circle")
                                        .foregroundStyle(isActive ? .blue : .secondary)
                                        .font(.body)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(preset.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)

                                        Text(summaryText(for: preset.settings))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }

                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button(role: .destructive) {
                                presetStore.deletePreset(preset)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.red.opacity(0.85))
                                    .padding(6)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            isActive ? Color.blue.opacity(0.14) : Color.white.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isActive ? Color.blue.opacity(0.7) : Color.white.opacity(0.07), lineWidth: 1)
                        )
                    }
                }
            }
        }
        .alert("Save Grading Look", isPresented: $isShowingSavePrompt) {
            TextField("Look name", text: $newPresetName)
            Button("Save") {
                presetStore.savePreset(name: newPresetName, settings: settings)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves your current 709 conversion, creative LUT, color sliders, and S-Curve.")
        }
    }

    private func applyPreset(_ preset: GradingPreset) {
        var applied = preset.settings
        applied.isBypassed = settings.isBypassed
        applied.isSplitScreenEnabled = settings.isSplitScreenEnabled
        applied.splitPosition = settings.splitPosition
        if let convId = applied.selectedConversionLUTId, lutStore.lutItem(for: convId) == nil {
            applied.selectedConversionLUTId = "builtin.dji_official_dlogm_to_709"
        }
        if let creativeId = applied.selectedCreativeLUTId, lutStore.lutItem(for: creativeId) == nil {
            applied.selectedCreativeLUTId = nil
        }
        settings = applied
    }

    private func isCurrentSettings(_ other: GradingSettings) -> Bool {
        var normalizedCurrent = settings
        normalizedCurrent.isBypassed = false
        normalizedCurrent.isSplitScreenEnabled = false
        normalizedCurrent.splitPosition = other.splitPosition
        return normalizedCurrent == other
    }

    private func summaryText(for s: GradingSettings) -> String {
        var parts: [String] = []
        if let conv = lutStore.lutItem(for: s.selectedConversionLUTId)?.name {
            parts.append(conv.replacingOccurrences(of: " → Rec.709", with: ""))
        } else {
            parts.append("Log")
        }
        if let creative = lutStore.lutItem(for: s.selectedCreativeLUTId)?.name {
            parts.append(creative)
        }
        if s.hasActiveSCurveChanges {
            parts.append("S-Curve")
        }
        return parts.joined(separator: " • ")
    }

    private func suggestedName() -> String {
        if let creative = lutStore.lutItem(for: settings.selectedCreativeLUTId)?.name {
            return creative
        }
        return "Look \(presetStore.presets.count + 1)"
    }
}
