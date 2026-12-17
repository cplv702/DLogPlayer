import SwiftUI
import AVFoundation

struct ExportSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: VideoPlayerController
    @ObservedObject var lutStore: LUTLibraryStore
    @StateObject private var exporter = VideoExporter()

    @State private var selectedCodec: ExportCodecOption = .hevc10Bit
    @State private var trimStart: Double = 0
    @State private var trimEnd: Double = 0

    private var clipDuration: Double {
        max(0.1, controller.duration)
    }

    private var isTrimmed: Bool {
        controller.duration > 0.25 && (trimStart > 0.05 || trimEnd < controller.duration - 0.05)
    }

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

                Section("Trim In / Out") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("In: \(formatTime(trimStart))")
                                .font(.caption.monospacedDigit())
                            Spacer()
                            Button("Use Playhead") {
                                trimStart = min(controller.currentTime, max(0, trimEnd - 0.25))
                            }
                            .font(.caption2.weight(.semibold))
                            .disabled(exporter.isExporting)
                        }
                        Slider(
                            value: $trimStart,
                            in: 0...max(0.05, trimEnd - 0.25)
                        )
                        .tint(.blue)
                        .disabled(exporter.isExporting || controller.duration <= 0.3)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Out: \(formatTime(trimEnd))")
                                .font(.caption.monospacedDigit())
                            Spacer()
                            Button("Use Playhead") {
                                trimEnd = max(controller.currentTime, min(clipDuration, trimStart + 0.25))
                            }
                            .font(.caption2.weight(.semibold))
                            .disabled(exporter.isExporting)
                        }
                        Slider(
                            value: $trimEnd,
                            in: min(clipDuration - 0.05, trimStart + 0.25)...clipDuration
                        )
                        .tint(.blue)
                        .disabled(exporter.isExporting || controller.duration <= 0.3)
                    }

                    HStack {
                        Text("Export Length: \(formatTime(max(0, trimEnd - trimStart)))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        if isTrimmed {
                            Button("Full Clip") {
                                trimStart = 0
                                trimEnd = controller.duration
                            }
                            .font(.caption.weight(.semibold))
                            .disabled(exporter.isExporting)
                        }
                    }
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
                                .tint(.blue)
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
                            .foregroundStyle(exporter.savedToPhotos ? .green : .blue)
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
                            let trimmedRange: CMTimeRange? = isTrimmed
                                ? CMTimeRange(
                                    start: CMTime(seconds: trimStart, preferredTimescale: 600),
                                    end: CMTime(seconds: trimEnd, preferredTimescale: 600)
                                )
                                : nil
                            exporter.startExport(
                                asset: asset,
                                settings: controller.settings,
                                conversionLUT: convLUT,
                                creativeLUT: creativeLUT,
                                codec: selectedCodec,
                                timeRange: trimmedRange
                            )
                        }
                        .fontWeight(.semibold)
                        .disabled(controller.currentAsset == nil)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            trimStart = 0
            trimEnd = max(0.1, controller.duration)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00.0" }
        let mins = Int(seconds) / 60
        let rem = seconds - Double(mins * 60)
        return String(format: "%d:%04.1f", mins, rem)
    }
}
