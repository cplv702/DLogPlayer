import SwiftUI
import AVFoundation

struct ExportSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: VideoPlayerController
    @ObservedObject var lutStore: LUTLibraryStore
    @StateObject private var exporter = VideoExporter()

    @State private var selectedCodec: ExportCodecOption = .hevc10Bit

    var body: some View {
        NavigationStack {
            Form {
                Section("Output Format") {
                    Picker("Codec", selection: $selectedCodec) {
                        ForEach(ExportCodecOption.allCases) { option in
                            VStack(alignment: .leading) {
                                Text(option.rawValue)
                                Text(option.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                    .disabled(exporter.isExporting)
                }

                Section("Active Grading Pipeline") {
                    LabeledContent("709 Conversion") {
                        Text(lutStore.lutItem(for: controller.settings.selectedConversionLUTId)?.name ?? "Bypass")
                    }
                    LabeledContent("Creative LUT") {
                        Text(lutStore.lutItem(for: controller.settings.selectedCreativeLUTId)?.name ?? "None")
                    }
                    LabeledContent("Color & Curve") {
                        Text(controller.settings.hasActiveSCurveChanges ? "Adjusted + S-Curve" : "Standard")
                    }
                }

                if exporter.isExporting {
                    Section("Rendering Rec.709 Master") {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: exporter.progress)
                                .tint(.orange)
                            HStack {
                                Text("Processing frames on GPU…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Int((exporter.progress * 100).rounded()))%")
                                    .font(.caption.monospacedDigit())
                            }
                        }
                        Button("Cancel Export", role: .destructive) {
                            exporter.cancel()
                        }
                    }
                } else if let url = exporter.exportedURL {
                    Section("Export Ready") {
                        Button {
                            Task { await exporter.saveToPhotos() }
                        } label: {
                            Label(
                                exporter.savedToPhotos ? "Saved to Photos" : "Save to Photos Library",
                                systemImage: exporter.savedToPhotos ? "checkmark.circle.fill" : "photo.on.rectangle"
                            )
                            .foregroundStyle(exporter.savedToPhotos ? .green : .orange)
                        }
                        .disabled(exporter.savedToPhotos)

                        ShareLink(item: url) {
                            Label("Share / Save to Files", systemImage: "square.and.arrow.up")
                        }
                    }
                }

                if let err = exporter.errorMessage {
                    Section {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Export Graded Video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        exporter.cancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if !exporter.isExporting && exporter.exportedURL == nil {
                        Button("Export") {
                            guard let asset = controller.currentAsset else { return }
                            let convLUT = lutStore.parsedLUT(for: controller.settings.selectedConversionLUTId)
                            let creativeLUT = lutStore.parsedLUT(for: controller.settings.selectedCreativeLUTId)
                            exporter.startExport(
                                asset: asset,
                                settings: controller.settings,
                                conversionLUT: convLUT,
                                creativeLUT: creativeLUT,
                                codec: selectedCodec
                            )
                        }
                        .fontWeight(.semibold)
                        .disabled(controller.currentAsset == nil)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
