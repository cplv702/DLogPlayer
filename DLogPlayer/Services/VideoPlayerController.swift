import Foundation
import AVFoundation
import CoreImage
import MetalKit
import Photos
import PhotosUI
import SwiftUI
import Combine
import UniformTypeIdentifiers
import UIKit

enum PlaybackSpeed: Double, CaseIterable, Identifiable {
    case x0_25 = 0.25
    case x0_5 = 0.5
    case x1 = 1.0
    case x1_5 = 1.5
    case x2 = 2.0

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .x0_25: return "0.25×"
        case .x0_5: return "0.5×"
        case .x1: return "1×"
        case .x1_5: return "1.5×"
        case .x2: return "2×"
        }
    }
}

enum ScopeMode: String, CaseIterable, Identifiable {
    case none = "Off"
    case histogram = "Histogram"
    case waveform = "Waveform"

    var id: String { rawValue }
}

private enum QueuedVideoItem {
    case photos(PhotosPickerItem)
    case localFile(url: URL, displayName: String)
}

struct ImportedMovieFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("import_\(UUID().uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

@MainActor
final class VideoPlayerController: ObservableObject {
    @Published var settings: GradingSettings {
        didSet {
            requestFrameRender(forceScope: true)
            schedulePersistSettings()
        }
    }
    @Published private(set) var assetInfo: VideoAssetInfo?
    @Published private(set) var currentAsset: AVURLAsset?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLooping = true
    @Published var playbackSpeed: PlaybackSpeed = .x1 {
        didSet {
            if isPlaying {
                player?.rate = Float(playbackSpeed.rawValue)
            }
        }
    }
    @Published var isMuted = false {
        didSet { player?.isMuted = isMuted }
    }
    @Published var isZebraEnabled = false {
        didSet { requestFrameRender() }
    }
    @Published var isFalseColorEnabled = false {
        didSet { requestFrameRender() }
    }
    @Published var scopeMode: ScopeMode = .none {
        didSet {
            if scopeMode != .none {
                requestFrameRender(forceScope: true)
            } else {
                if !isCurveTabVisible {
                    histogram = nil
                }
                waveform = nil
            }
        }
    }
    var isCurveTabVisible = false {
        didSet {
            if isCurveTabVisible {
                requestFrameRender(forceScope: true)
            } else if scopeMode != .histogram {
                histogram = nil
            }
        }
    }
    @Published var isPeekingOriginal = false {
        didSet {
            if oldValue != isPeekingOriginal {
                requestFrameRender()
            }
        }
    }
    @Published private(set) var histogram: HistogramData?
    @Published private(set) var waveform: WaveformData?
    @Published private(set) var queueCount: Int = 0
    @Published private(set) var queueIndex: Int = 0
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var isLoadingVideo = false
    @Published var loadErrorMessage: String?
    @Published var statusToastMessage: String?

    var canGoPrevious: Bool { queueCount > 1 && queueIndex > 0 }
    var canGoNext: Bool { queueCount > 1 && queueIndex < queueCount - 1 }

    let pipeline = ColorGradingPipeline()
    let lutStore: LUTLibraryStore

    private var player: AVPlayer?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var displayLink: CADisplayLink?
    private var timeObserverToken: Any?
    private var endObserver: NSObjectProtocol?

    private weak var metalView: MTKView?
    private weak var renderer: MetalVideoRenderer?

    private var lastPixelBuffer: CVPixelBuffer?
    private var videoOrientation: CGImagePropertyOrientation = .up
    private var needsRender = false
    private var forceScopeUpdate = false
    private var lastScopeTime: CFTimeInterval = 0
    private var isScrubbing = false
    private var temporaryVideoURL: URL?
    private var queueItems: [QueuedVideoItem] = []
    private var queuedTempURLs: [URL] = []
    private var persistTask: Task<Void, Never>?

    init(lutStore: LUTLibraryStore) {
        self.lutStore = lutStore
        var loaded = GradingPresetStore.loadLastSettings()
        if let convId = loaded.selectedConversionLUTId, lutStore.lutItem(for: convId) == nil {
            loaded.selectedConversionLUTId = "builtin.dji_official_dlogm_to_709"
        }
        if let creativeId = loaded.selectedCreativeLUTId, lutStore.lutItem(for: creativeId) == nil {
            loaded.selectedCreativeLUTId = nil
        }
        // Always start monitor comparison switches off cleanly
        loaded.isBypassed = false
        self.settings = loaded
    }

    deinit {
        displayLink?.invalidate()
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
        }
    }

    func attach(metalView: MTKView, renderer: MetalVideoRenderer) {
        self.metalView = metalView
        self.renderer = renderer
        requestFrameRender()
    }

    func loadFromPhotosPicker(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        cleanupQueuedFiles()
        queueItems = items.map { .photos($0) }
        queueCount = queueItems.count
        queueIndex = 0
        await loadQueuedItem(at: 0)
    }

    func loadFromFilesApp(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isLoadingVideo = true
        loadErrorMessage = nil
        cleanupQueuedFiles()

        var importedItems: [QueuedVideoItem] = []
        for url in urls {
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent("queue_\(UUID().uuidString).\(ext)")
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: url, to: dest)
                queuedTempURLs.append(dest)
                importedItems.append(.localFile(url: dest, displayName: url.lastPathComponent))
            } catch {
                loadErrorMessage = "Could not open \(url.lastPathComponent): \(error.localizedDescription)"
            }
        }

        isLoadingVideo = false
        guard !importedItems.isEmpty else { return }
        queueItems = importedItems
        queueCount = importedItems.count
        queueIndex = 0
        await loadQueuedItem(at: 0)
    }

    func selectNextClip() async {
        guard canGoNext else { return }
        await loadQueuedItem(at: queueIndex + 1)
    }

    func selectPreviousClip() async {
        guard canGoPrevious else { return }
        await loadQueuedItem(at: queueIndex - 1)
    }

    private func loadQueuedItem(at index: Int) async {
        guard queueItems.indices.contains(index) else { return }
        queueIndex = index
        isLoadingVideo = true
        loadErrorMessage = nil
        defer { isLoadingVideo = false }

        switch queueItems[index] {
        case .photos(let item):
            do {
                guard let imported = try await item.loadTransferable(type: ImportedMovieFile.self) else {
                    loadErrorMessage = "Could not load selected video from Photos."
                    return
                }
                cleanupPreviousTemporaryFile(except: imported.url)
                temporaryVideoURL = imported.url
                await loadVideo(url: imported.url, displayName: imported.url.lastPathComponent)
            } catch {
                loadErrorMessage = "Failed to import video: \(error.localizedDescription)"
            }
        case .localFile(let url, let displayName):
            await loadVideo(url: url, displayName: displayName)
        }
    }

    func togglePlayPause() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            if duration > 0 && currentTime >= duration - 0.05 {
                seek(to: 0)
            }
            player.playImmediately(atRate: Float(playbackSpeed.rawValue))
            isPlaying = true
        }
    }

    func cyclePlaybackSpeed() {
        let all = PlaybackSpeed.allCases
        if let idx = all.firstIndex(of: playbackSpeed) {
            playbackSpeed = all[(idx + 1) % all.count]
        }
    }

    func toggleLoop() {
        isLooping.toggle()
    }

    func toggleMute() {
        isMuted.toggle()
    }

    func toggleZebras() {
        isZebraEnabled.toggle()
    }

    func toggleFalseColor() {
        isFalseColorEnabled.toggle()
    }

    func cycleScopeMode() {
        let all = ScopeMode.allCases
        if let idx = all.firstIndex(of: scopeMode) {
            scopeMode = all[(idx + 1) % all.count]
        }
    }

    func captureAndSaveStillFrame() async {
        guard let buffer = lastPixelBuffer else { return }
        let sourceImage = orientedSourceImage(from: buffer)

        var stillSettings = settings
        stillSettings.isSplitScreenEnabled = false

        let convLUT = lutStore.parsedLUT(for: stillSettings.selectedConversionLUTId)
        let creativeLUT = lutStore.parsedLUT(for: stillSettings.selectedCreativeLUTId)

        let graded = pipeline.apply(
            to: sourceImage,
            settings: stillSettings,
            conversionLUT: convLUT,
            creativeLUT: creativeLUT,
            showZebras: false,
            showFalseColor: false
        )

        let colorSpace = CGColorSpace(name: CGColorSpace.itur_709) ?? CGColorSpaceCreateDeviceRGB()
        guard let cgImage = pipeline.ciContext.createCGImage(
            graded,
            from: graded.extent,
            format: .RGBA8,
            colorSpace: colorSpace
        ) else {
            loadErrorMessage = "Could not render still frame."
            return
        }

        let uiImage = UIImage(cgImage: cgImage)
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            loadErrorMessage = "Photo Library write access was denied in Settings."
            return
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: uiImage)
            }
            statusToastMessage = "Still frame saved to Photos"
        } catch {
            loadErrorMessage = "Could not save still frame: \(error.localizedDescription)"
        }
    }

    func requestFrameRender(forceScope: Bool = false) {
        needsRender = true
        if forceScope {
            forceScopeUpdate = true
        }
        renderCachedFrameIfNeeded()
    }

    private func schedulePersistSettings() {
        persistTask?.cancel()
        let snapshot = settings
        persistTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            GradingPresetStore.saveLastSettings(snapshot)
        }
    }

    func beginScrubbing() {
        isScrubbing = true
        if isPlaying {
            player?.pause()
            isPlaying = false
        }
    }

    func scrub(to seconds: Double) {
        currentTime = max(0, min(duration, seconds))
        let target = CMTime(seconds: currentTime, preferredTimescale: 600)
        player?.seek(to: target, toleranceBefore: CMTime(seconds: 0.03, preferredTimescale: 600), toleranceAfter: CMTime(seconds: 0.03, preferredTimescale: 600))
    }

    func endScrubbing(at seconds: Double) {
        isScrubbing = false
        seek(to: seconds)
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(duration, seconds))
        currentTime = clamped
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        player?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.pullCurrentFrameAndRender()
            }
        }
    }

    func stepFrame(forward: Bool) {
        guard let info = assetInfo else { return }
        if isPlaying {
            player?.pause()
            isPlaying = false
        }
        let step = 1.0 / max(1.0, info.frameRate)
        seek(to: currentTime + (forward ? step : -step))
    }

    // MARK: - Private Setup & Rendering

    private func loadVideo(url: URL, displayName: String) async {
        tearDownPlayer()

        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let info = await VideoAssetInfo.inspect(asset: asset, filename: displayName)
        let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        if let firstTrack = tracks.first {
            let transform = (try? await firstTrack.load(.preferredTransform)) ?? .identity
            videoOrientation = Self.orientation(from: transform)
        } else {
            videoOrientation = .up
        }

        // Preserve native 10-bit YUV / GPU compatibility by omitting forced 8-bit BGRA pixel format
        let outputAttrs: [String: Any] = [
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: outputAttrs)
        output.suppressesPlayerRendering = true

        let item = AVPlayerItem(asset: asset)
        item.add(output)

        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.actionAtItemEnd = .none
        avPlayer.isMuted = isMuted

        self.currentAsset = asset
        self.assetInfo = info
        self.duration = info.durationSeconds
        self.currentTime = 0
        self.videoOutput = output
        self.player = avPlayer

        let interval = CMTime(seconds: 1.0 / 30.0, preferredTimescale: 600)
        timeObserverToken = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, !self.isScrubbing else { return }
                self.currentTime = max(0, CMTimeGetSeconds(time))
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isLooping {
                    self.player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
                    self.player?.playImmediately(atRate: Float(self.playbackSpeed.rawValue))
                } else {
                    self.player?.pause()
                    self.isPlaying = false
                }
            }
        }

        startDisplayLink()

        // Pull initial frame cleanly once player item is ready
        try? await Task.sleep(nanoseconds: 120_000_000)
        pullCurrentFrameAndRender()
        avPlayer.playImmediately(atRate: Float(playbackSpeed.rawValue))
        isPlaying = true
    }

    private func tearDownPlayer() {
        displayLink?.invalidate()
        displayLink = nil

        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
            timeObserverToken = nil
        }

        player?.pause()
        player = nil
        videoOutput = nil
        lastPixelBuffer = nil
        isPlaying = false
    }

    private func startDisplayLink() {
        displayLink?.invalidate()
        let link = CADisplayLink(target: DisplayLinkProxy { [weak self] in
            self?.onDisplayTick()
        }, selector: #selector(DisplayLinkProxy.tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func onDisplayTick() {
        guard let videoOutput else { return }
        let hostTime = CACurrentMediaTime()
        let itemTime = videoOutput.itemTime(forHostTime: hostTime)

        if videoOutput.hasNewPixelBuffer(forItemTime: itemTime),
           let buffer = videoOutput.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
            lastPixelBuffer = buffer
            needsRender = true
        }

        renderCachedFrameIfNeeded()
    }

    private func pullCurrentFrameAndRender() {
        guard let videoOutput, let player else { return }
        let itemTime = player.currentTime()
        if let buffer = videoOutput.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
            lastPixelBuffer = buffer
            needsRender = true
            renderCachedFrameIfNeeded()
        }
    }

    private func orientedSourceImage(from buffer: CVPixelBuffer) -> CIImage {
        var sourceImage = CIImage(cvPixelBuffer: buffer)
        if videoOrientation != .up {
            sourceImage = sourceImage.oriented(videoOrientation)
        }
        if settings.anamorphicSqueeze > 1.01 {
            sourceImage = sourceImage.transformed(by: CGAffineTransform(scaleX: settings.anamorphicSqueeze, y: 1.0))
        }
        return sourceImage
    }

    private func renderCachedFrameIfNeeded() {
        guard needsRender, let buffer = lastPixelBuffer else { return }
        needsRender = false

        let sourceImage = orientedSourceImage(from: buffer)
        var effectiveSettings = settings
        if isPeekingOriginal {
            effectiveSettings.isBypassed = true
            effectiveSettings.isSplitScreenEnabled = false
        }

        let convLUT = lutStore.parsedLUT(for: effectiveSettings.selectedConversionLUTId)
        let creativeLUT = lutStore.parsedLUT(for: effectiveSettings.selectedCreativeLUTId)

        let graded = pipeline.apply(
            to: sourceImage,
            settings: effectiveSettings,
            conversionLUT: convLUT,
            creativeLUT: creativeLUT,
            showZebras: false,
            showFalseColor: false
        )

        if scopeMode != .none || isCurveTabVisible {
            let now = CACurrentMediaTime()
            if !isPlaying || forceScopeUpdate || (now - lastScopeTime) >= 0.08 {
                forceScopeUpdate = false
                lastScopeTime = now
                if scopeMode == .histogram || isCurveTabVisible {
                    histogram = pipeline.computeHistogram(from: graded)
                }
                if scopeMode == .waveform {
                    waveform = pipeline.computeWaveform(from: graded)
                }
            }
        }

        var displayImage = graded
        if isFalseColorEnabled {
            displayImage = pipeline.applyFalseColorOverlay(to: displayImage, extent: displayImage.extent)
        }
        if isZebraEnabled {
            displayImage = pipeline.applyZebraOverlay(to: displayImage, extent: displayImage.extent)
        }

        renderer?.update(image: displayImage)
        metalView?.setNeedsDisplay()
    }

    private func cleanupPreviousTemporaryFile(except newURL: URL) {
        if let old = temporaryVideoURL, old != newURL {
            try? FileManager.default.removeItem(at: old)
        }
    }

    private func cleanupQueuedFiles() {
        for url in queuedTempURLs {
            try? FileManager.default.removeItem(at: url)
        }
        queuedTempURLs.removeAll()
    }

    private static func orientation(from transform: CGAffineTransform) -> CGImagePropertyOrientation {
        if transform.a == 0 && transform.b == 1.0 && transform.c == -1.0 && transform.d == 0 {
            return .right
        } else if transform.a == 0 && transform.b == -1.0 && transform.c == 1.0 && transform.d == 0 {
            return .left
        } else if transform.a == -1.0 && transform.b == 0 && transform.c == 0 && transform.d == -1.0 {
            return .down
        } else {
            return .up
        }
    }
}

private final class DisplayLinkProxy: NSObject {
    private let callback: () -> Void
    init(_ callback: @escaping () -> Void) {
        self.callback = callback
    }
    @objc func tick() {
        callback()
    }
}
