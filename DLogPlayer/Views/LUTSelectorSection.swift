import SwiftUI

struct LUTSelectorSection: View {
    let title: String
    let emptyOptionTitle: String
    let category: LUTCategory
    let items: [LUTItem]
    @Binding var selectedLUTId: String?
    @Binding var intensity: Double
    var onImportTapped: () -> Void
    var onDeleteCustomLUT: (LUTItem) -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer()
                Button {
                    onImportTapped()
                } label: {
                    Label("Import .cube", systemImage: "square.and.arrow.down")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.orange.opacity(0.18), in: Capsule())
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
            }

            if selectedLUTId != nil {
                GradingSliderRow(
                    title: "Intensity",
                    valueText: "\(Int((intensity * 100).rounded()))%",
                    value: $intensity,
                    range: 0.0...1.0,
                    defaultValue: category == .conversion709 ? 1.0 : 0.85
                )
            }

            VStack(spacing: 8) {
                LUTOptionRow(
                    name: emptyOptionTitle,
                    subtitle: "Pass signal through unchanged",
                    isSelected: selectedLUTId == nil,
                    isCustom: false,
                    onSelect: { selectedLUTId = nil },
                    onDelete: nil
                )

                ForEach(items) { item in
                    LUTOptionRow(
                        name: item.name,
                        subtitle: item.subtitle,
                        isSelected: selectedLUTId == item.id,
                        isCustom: !item.isBuiltIn,
                        onSelect: { selectedLUTId = item.id },
                        onDelete: item.isBuiltIn ? nil : {
                            if selectedLUTId == item.id {
                                selectedLUTId = nil
                            }
                            onDeleteCustomLUT(item)
                        }
                    )
                }
            }
        }
    }
}

private struct LUTOptionRow: View {
    let name: String
    let subtitle: String
    let isSelected: Bool
    let isCustom: Bool
    let onSelect: () -> Void
    let onDelete: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? .orange : .secondary)
                        .font(.body)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if isCustom {
                                Text(".CUBE")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.blue.opacity(0.22), in: RoundedRectangle(cornerRadius: 4))
                                    .foregroundStyle(.cyan)
                            }
                        }
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let onDelete {
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.red.opacity(0.85))
                        .padding(6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            isSelected ? Color.orange.opacity(0.14) : Color.white.opacity(0.05),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.orange.opacity(0.7) : Color.white.opacity(0.07), lineWidth: 1)
        )
    }
}
