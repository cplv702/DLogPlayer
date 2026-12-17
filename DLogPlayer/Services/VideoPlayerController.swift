import Foundation
import AVFoundation
import CoreImage
import MetalKit
import PhotosUI
import SwiftUI
import Combine
import UniformTypeIdentifiers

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
            requestFrameRender(forceHistogram: true)
            schedulePersistSettings()
        }
    }
    @Published private(set) var assetInfo: VideoAssetInfo?
    @Published private(set) var currentAsset: AVURLAsset?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLooping = true
    @Published var isMuted = false {
        didSet { player?.isMuted = isMuted }
    }
    @Published var isZebraEnabled = false {
        didSet { requestFrameRender() }
    }
    @Published var isHistogramVisible = false {
        didSet {
            if isHistogramVisible {
                requestFrameRender(forceHistogram: true)
            } else {
                histogram = nil
            }
        }
    }
    @Published private(set) var histogram: HistogramData?
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var isLoadingVideo = false
    @Published var loadErrorMessage: String?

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
    private var forceHistogramUpdate = false
    private var lastHistogramTime: CFTimeInterval = 0
    private var isScrubbing = false
    private var temporaryVideoURL: URL?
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

    func loadFromPhotosPicker(_ item: PhotosPickerItem) async {
        isLoadingVideo = true
        loadErrorMessage = nil
        defer { isLoadingVideo = false }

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
    }

    func loadFromFilesApp(_ url: URL) async {
        isLoadingVideo = true
        loadErrorMessage = nil
        defer { isLoadingVideo = false }

        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("file_\(UUID().uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: url, to: dest)
            cleanupPreviousTemporaryFile(except: dest)
            temporaryVideoURL = dest
            await loadVideo(url: dest, displayName: url.lastPathComponent)
        } catch {
            loadErrorMessage = "Could not open video file: \(error.localizedDescription)"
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
            player.play()
            isPlaying = true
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

    func toggleHistogram() {
        isHistogramVisible.toggle()
    }

    func requestFrameRender(forceHistogram: Bool = false) {
        needsRender = true
        if forceHistogram {
            forceHistogramUpdate = true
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
                    self.player?.play()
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
        avPlayer.play()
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

    private func renderCachedFrameIfNeeded() {
        guard needsRender, let buffer = lastPixelBuffer else { return }
        needsRender = false

        var sourceImage = CIImage(cvPixelBuffer: buffer)
        if videoOrientation != .up {
            sourceImage = sourceImage.oriented(videoOrientation)
        }

        let convLUT = lutStore.parsedLUT(for: settings.selectedConversionLUTId)
        let creativeLUT = lutStore.parsedLUT(for: settings.selectedCreativeLUTId)

        let graded = pipeline.apply(
            to: sourceImage,
            settings: settings,
            conversionLUT: convLUT,
            creativeLUT: creativeLUT,
            showZebras: false
        )

        if isHistogramVisible {
            let now = CACurrentMediaTime()
            if !isPlaying || forceHistogramUpdate || (now - lastHistogramTime) >= 0.08 {
                forceHistogramUpdate = false
                lastHistogramTime = now
                histogram = pipeline.computeHistogram(from: graded)
            }
        }

        let displayImage = isZebraEnabled
            ? pipeline.applyZebraOverlay(to: graded, extent: graded.extent)
            : graded

        renderer?.update(image: displayImage)
        metalView?.setNeedsDisplay()
    }

    private func cleanupPreviousTemporaryFile(except newURL: URL) {
        if let old = temporaryVideoURL, old != newURL {
            try? FileManager.default.removeItem(at: old)
        }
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
