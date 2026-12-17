import Foundation
import AVFoundation
import CoreImage
import Photos
import VideoToolbox

enum ExportCodecOption: String, CaseIterable, Identifiable {
    case hevc10Bit = "HEVC 10-bit"
    case h264 = "H.264 8-bit"
    case proRes422 = "ProRes 422"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .hevc10Bit: return "Best quality/size, 10-bit Rec.709"
        case .h264: return "Maximum compatibility"
        case .proRes422: return "Editing master (large file)"
        }
    }
}

enum ExportError: LocalizedError {
    case missingVideoTrack
    case readerCreationFailed(String)
    case writerCreationFailed(String)
    case cancelled
    case photoLibraryDenied
    case encodingFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingVideoTrack: return "The video asset has no readable video track."
        case .readerCreationFailed(let msg): return "Export reader failed: \(msg)"
        case .writerCreationFailed(let msg): return "Export writer failed: \(msg)"
        case .cancelled: return "Export was cancelled."
        case .photoLibraryDenied: return "Photo Library write access was denied in Settings."
        case .encodingFailed(let msg): return "Video encoding failed: \(msg)"
        }
    }
}

@MainActor
final class VideoExporter: ObservableObject {
    @Published private(set) var isExporting = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var exportedURL: URL?
    @Published private(set) var savedToPhotos = false
    @Published var errorMessage: String?

    private var activeTask: Task<Void, Never>?

    func startExport(
        asset: AVURLAsset,
        settings: GradingSettings,
        conversionLUT: ParsedCubeLUT?,
        creativeLUT: ParsedCubeLUT?,
        codec: ExportCodecOption,
        timeRange: CMTimeRange? = nil
    ) {
        cancel()

        isExporting = true
        progress = 0
        exportedURL = nil
        savedToPhotos = false
        errorMessage = nil

        // Capture grading state without split-screen wipe for final export
        var exportSettings = settings
        exportSettings.isSplitScreenEnabled = false

        activeTask = Task {
            do {
                let outputURL = try await Self.renderVideo(
                    asset: asset,
                    settings: exportSettings,
                    conversionLUT: conversionLUT,
                    creativeLUT: creativeLUT,
                    codec: codec,
                    timeRange: timeRange,
                    onProgress: { [weak self] value in
                        Task { @MainActor in
                            self?.progress = value
                        }
                    }
                )
                self.exportedURL = outputURL
                self.progress = 1.0
                self.isExporting = false
            } catch is CancellationError {
                self.isExporting = false
            } catch {
                self.errorMessage = error.localizedDescription
                self.isExporting = false
            }
        }
    }

    func cancel() {
        activeTask?.cancel()
        activeTask = nil
        isExporting = false
    }

    func saveToPhotos() async {
        guard let url = exportedURL else { return }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            errorMessage = ExportError.photoLibraryDenied.localizedDescription
            return
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
            savedToPhotos = true
        } catch {
            errorMessage = "Could not save to Photos: \(error.localizedDescription)"
        }
    }

    private static func renderVideo(
        asset: AVURLAsset,
        settings: GradingSettings,
        conversionLUT: ParsedCubeLUT?,
        creativeLUT: ParsedCubeLUT?,
        codec: ExportCodecOption,
        timeRange: CMTimeRange?,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            throw ExportError.missingVideoTrack
        }
        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []

        let duration = try await asset.load(.duration)
        let exportRange = timeRange ?? CMTimeRange(start: .zero, duration: duration)
        let startSeconds = max(0.0, CMTimeGetSeconds(exportRange.start))
        let totalSeconds = max(0.01, CMTimeGetSeconds(exportRange.duration))
        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let nominalFPS = max(1.0, Double(try await videoTrack.load(.nominalFrameRate)))
        let estimatedDataRate = Double(try await videoTrack.load(.estimatedDataRate))

        let transformed = naturalSize.applying(preferredTransform)
        let squeeze = settings.anamorphicSqueeze > 1.01 ? settings.anamorphicSqueeze : 1.0
        let renderSize = CGSize(
            width: max(2, Int((abs(transformed.width) * squeeze).rounded()) & ~1),
            height: max(2, Int(abs(transformed.height).rounded()) & ~1)
        )

        let pipeline = ColorGradingPipeline()

        let videoComposition = AVMutableVideoComposition(asset: asset) { request in
            let source = squeeze > 1.01
                ? request.sourceImage.transformed(by: CGAffineTransform(scaleX: squeeze, y: 1.0))
                : request.sourceImage
            let graded = pipeline.apply(
                to: source,
                settings: settings,
                conversionLUT: conversionLUT,
                creativeLUT: creativeLUT
            )
            request.finish(with: graded, context: pipeline.ciContext)
        }
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(round(nominalFPS)))
        videoComposition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        videoComposition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        videoComposition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("DLogPlayer_Export_\(UUID().uuidString.prefix(8)).mov")
        if FileManager.default.fileExists(atPath: outURL.path) {
            try FileManager.default.removeItem(at: outURL)
        }

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
            if timeRange != nil {
                reader.timeRange = exportRange
            }
        } catch {
            throw ExportError.readerCreationFailed(error.localizedDescription)
        }

        let readerPixelFormat: OSType
        switch codec {
        case .hevc10Bit:
            readerPixelFormat = kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        case .h264:
            readerPixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        case .proRes422:
            readerPixelFormat = kCVPixelFormatType_32BGRA
        }

        let videoReaderOutput = AVAssetReaderVideoCompositionOutput(
            videoTracks: [videoTrack],
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: readerPixelFormat]
        )
        videoReaderOutput.videoComposition = videoComposition
        videoReaderOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoReaderOutput) else {
            throw ExportError.readerCreationFailed("Cannot attach video composition reader output.")
        }
        reader.add(videoReaderOutput)

        var audioReaderOutput: AVAssetReaderTrackOutput?
        if let audioTrack = audioTracks.first {
            let audioOut = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
            audioOut.alwaysCopiesSampleData = false
            if reader.canAdd(audioOut) {
                reader.add(audioOut)
                audioReaderOutput = audioOut
            }
        }

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outURL, fileType: .mov)
        } catch {
            throw ExportError.writerCreationFailed(error.localizedDescription)
        }

        let targetBitrate = max(Int(estimatedDataRate), Int(renderSize.width * renderSize.height * 4.5))
        let colorProps: [String: Any] = [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
        ]

        let writerVideoSettings: [String: Any]
        switch codec {
        case .hevc10Bit:
            writerVideoSettings = [
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoWidthKey: Int(renderSize.width),
                AVVideoHeightKey: Int(renderSize.height),
                AVVideoColorPropertiesKey: colorProps,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: targetBitrate,
                    AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel as String
                ]
            ]
        case .h264:
            writerVideoSettings = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: Int(renderSize.width),
                AVVideoHeightKey: Int(renderSize.height),
                AVVideoColorPropertiesKey: colorProps,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: targetBitrate,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
                ]
            ]
        case .proRes422:
            writerVideoSettings = [
                AVVideoCodecKey: AVVideoCodecType.proRes422,
                AVVideoWidthKey: Int(renderSize.width),
                AVVideoHeightKey: Int(renderSize.height),
                AVVideoColorPropertiesKey: colorProps
            ]
        }

        let videoWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: writerVideoSettings)
        videoWriterInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoWriterInput) else {
            throw ExportError.writerCreationFailed("Device cannot encode \(codec.rawValue).")
        }
        writer.add(videoWriterInput)

        var audioWriterInput: AVAssetWriterInput?
        if audioReaderOutput != nil {
            let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil)
            audioInput.expectsMediaDataInRealTime = false
            if writer.canAdd(audioInput) {
                writer.add(audioInput)
                audioWriterInput = audioInput
            }
        }

        guard reader.startReading() else {
            throw ExportError.readerCreationFailed(reader.error?.localizedDescription ?? "Unknown error")
        }
        guard writer.startWriting() else {
            throw ExportError.writerCreationFailed(writer.error?.localizedDescription ?? "Unknown error")
        }
        writer.startSession(atSourceTime: exportRange.start)

        let videoQueue = DispatchQueue(label: "com.dlogplayer.export.video")
        let audioQueue = DispatchQueue(label: "com.dlogplayer.export.audio")

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let group = DispatchGroup()
            var encounteredError: Error?
            let errorLock = NSLock()

            func recordError(_ err: Error) {
                errorLock.lock()
                if encounteredError == nil { encounteredError = err }
                errorLock.unlock()
            }

            group.enter()
            videoWriterInput.requestMediaDataWhenReady(on: videoQueue) {
                while videoWriterInput.isReadyForMoreMediaData {
                    if Task.isCancelled {
                        reader.cancelReading()
                        videoWriterInput.markAsFinished()
                        recordError(CancellationError())
                        group.leave()
                        return
                    }
                    if let sample = videoReaderOutput.copyNextSampleBuffer() {
                        let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
                        onProgress(min(0.99, max(0, (pts - startSeconds) / totalSeconds)))
                        if !videoWriterInput.append(sample) {
                            recordError(writer.error ?? ExportError.encodingFailed("Video sample append failed"))
                            videoWriterInput.markAsFinished()
                            group.leave()
                            return
                        }
                    } else {
                        videoWriterInput.markAsFinished()
                        group.leave()
                        return
                    }
                }
            }

            if let audioReaderOutput, let audioWriterInput {
                group.enter()
                audioWriterInput.requestMediaDataWhenReady(on: audioQueue) {
                    while audioWriterInput.isReadyForMoreMediaData {
                        if Task.isCancelled {
                            audioWriterInput.markAsFinished()
                            group.leave()
                            return
                        }
                        if let sample = audioReaderOutput.copyNextSampleBuffer() {
                            if !audioWriterInput.append(sample) {
                                audioWriterInput.markAsFinished()
                                group.leave()
                                return
                            }
                        } else {
                            audioWriterInput.markAsFinished()
                            group.leave()
                            return
                        }
                    }
                }
            }

            group.notify(queue: .global(qos: .userInitiated)) {
                if let err = encounteredError {
                    writer.cancelWriting()
                    continuation.resume(throwing: err)
                    return
                }
                if reader.status == .failed {
                    writer.cancelWriting()
                    continuation.resume(throwing: ExportError.readerCreationFailed(reader.error?.localizedDescription ?? "Read failed"))
                    return
                }
                writer.finishWriting {
                    if writer.status == .completed {
                        continuation.resume()
                    } else {
                        continuation.resume(throwing: ExportError.encodingFailed(writer.error?.localizedDescription ?? "Finish writing failed"))
                    }
                }
            }
        }

        return outURL
    }
}
