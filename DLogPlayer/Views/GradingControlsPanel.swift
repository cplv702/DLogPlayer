import SwiftUI

enum GradingTab: String, CaseIterable, Identifiable {
    case conversion = "709"
    case creative = "Look"
    case color = "Color"
    case sCurve = "Curve"
    case presets = "Presets"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .conversion: return "camera.filters"
        case .creative: return "wand.and.stars"
        case .color: return "slider.horizontal.3"
        case .sCurve: return "point.topleft.down.to.point.bottomright.curvepath"
        case .presets: return "bookmark.fill"
        }
    }
}

struct GradingControlsPanel: View {
    @Binding var settings: GradingSettings
    @ObservedObject var lutStore: LUTLibraryStore
    @ObservedObject var presetStore: GradingPresetStore
    @Binding var activeTab: GradingTab
    var lumaHistogram: [Float]? = nil
    var onRequestCubeImport: (LUTCategory) -> Void

    private func hasActiveChanges(for tab: GradingTab) -> Bool {
        switch tab {
        case .conversion: return settings.hasConversionLUT
        case .creative: return settings.hasCreativeLUT
        case .color: return settings.hasColorAdjustments
        case .sCurve: return settings.hasActiveSCurveChanges
        case .presets: return false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Tab Bar
            HStack(spacing: 6) {
                ForEach(GradingTab.allCases) { tab in
                    let isSelected = activeTab == tab
                    let isActive = hasActiveChanges(for: tab)
                    Button {
                        HapticFeedback.selection()
                        activeTab = tab
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: tab.icon)
                                .font(.caption2)
                            Text(tab.rawValue)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 8)
                        .background(
                            isSelected ? Color.blue.opacity(0.22) : Color.white.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isSelected ? Color.blue : Color.clear, lineWidth: 1)
                        )
                        .overlay(alignment: .topTrailing) {
                            if isActive {
                                Circle()
                                    .fill(Color.blue)
                                    .frame(width: 5, height: 5)
                                    .padding(4)
                            }
                        }
                        .foregroundStyle(isSelected ? .blue : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            Divider().overlay(Color.white.opacity(0.08))

            ScrollView {
                VStack(spacing: 14) {
                    switch activeTab {
                    case .conversion:
                        LUTSelectorSection(
                            title: "Rec.709 Conversion LUT",
                            emptyOptionTitle: "Bypass (Original Log)",
                            category: .conversion709,
                            items: lutStore.conversionLUTs,
                            selectedLUTId: $settings.selectedConversionLUTId,
                            intensity: $settings.conversionIntensity,
                            onImportTapped: { onRequestCubeImport(.conversion709) },
                            onDeleteCustomLUT: { lutStore.deleteCustomLUT($0) }
                        )
                    case .creative:
                        LUTSelectorSection(
                            title: "Creative Look LUT",
                            emptyOptionTitle: "None",
                            category: .creative,
                            items: lutStore.creativeLUTs,
                            selectedLUTId: $settings.selectedCreativeLUTId,
                            intensity: $settings.creativeIntensity,
                            onImportTapped: { onRequestCubeImport(.creative) },
                            onDeleteCustomLUT: { lutStore.deleteCustomLUT($0) }
                        )
                    case .color:
                        BasicColorSection(settings: $settings)
                    case .sCurve:
                        SCurveEditorView(
                            points: $settings.sCurvePoints,
                            isEnabled: $settings.isSCurveEnabled,
                            lumaHistogram: lumaHistogram,
                            onReset: { settings.resetSCurve() }
                        )
                    case .presets:
                        PresetsSectionView(
                            settings: $settings,
                            presetStore: presetStore,
                            lutStore: lutStore
                        )
                    }
                }
                .padding(14)
            }
        }
        .background(Color(white: 0.08))
    }
}
