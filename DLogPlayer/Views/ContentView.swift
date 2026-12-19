import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var lutStore: LUTLibraryStore
    @StateObject private var presetStore = GradingPresetStore()
    @StateObject private var playerController: VideoPlayerController

    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var activeTab: GradingTab = .conversion
    @State private var isShowingPhotosPicker = false
    @State private var isShowingVideoImporter = false
    @State private var isShowingCubeImporter = false
    @State private var pendingCubeCategory: LUTCategory = .creative
    @State private var isShowingExportSheet = false
    @State private var isPanelCollapsedInLandscape = false
    @State private var isWideContainer = false
    @State private var isFullscreenMonitor = false
    @State private var isFullscreenHUDHidden = false
    @State private var frameGuidePreset: FrameGuidePreset = .none
    @State private var alertMessage: String?

    @State private var zoomScale: CGFloat = 1.0
    @State private var liveZoomMultiplier: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero

    init() {
        let store = LUTLibraryStore()
        _lutStore = StateObject(wrappedValue: store)
        _playerController = StateObject(wrappedValue: VideoPlayerController(lutStore: store))
    }

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    private var isLandscape: Bool {
        verticalSizeClass == .compact || isWideContainer
    }

    private var hasActiveMonitorTool: Bool {
        playerController.scopeMode != .none
            || playerController.isZebraEnabled
            || playerController.isFalseColorEnabled
            || frameGuidePreset != .none
            || playerController.settings.anamorphicSqueeze > 1.01
    }

    var body: some View {
        NavigationStack {
            GeometryReader { rootGeo in
                let wideLayout = verticalSizeClass == .compact || rootGeo.size.width > rootGeo.size.height
                Group {
                    if isFullscreenMonitor {
                        videoMonitorCanvas
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .ignoresSafeArea()
                    } else if wideLayout {
                        HStack(spacing: 0) {
                            playerStageView
                                .frame(maxWidth: .infinity, maxHeight: .infinity)

                            if !isPanelCollapsedInLandscape {
                                Divider().overlay(Color.white.opacity(0.1))
                                GradingControlsPanel(
                                    settings: $playerController.settings,
                                    lutStore: lutStore,
                                    presetStore: presetStore,
                                    activeTab: $activeTab,
                                    lumaHistogram: playerController.histogram?.luma,
                                    onRequestCubeImport: beginCubeImport
                                )
                                .frame(width: isPad ? 370 : 340)
                            }
                        }
                    } else {
                        VStack(spacing: 0) {
                            playerStageView
                                .frame(maxWidth: .infinity)
                                .frame(height: isPad ? max(360, rootGeo.size.height * 0.56) : 310)

                            Divider().overlay(Color.white.opacity(0.1))

                            GradingControlsPanel(
                                settings: $playerController.settings,
                                lutStore: lutStore,
                                presetStore: presetStore,
                                activeTab: $activeTab,
                                lumaHistogram: playerController.histogram?.luma,
                                onRequestCubeImport: beginCubeImport
                            )
                        }
                    }
                }
                .onAppear {
                    isWideContainer = rootGeo.size.width > rootGeo.size.height
                    playerController.isCurveTabVisible = (activeTab == .sCurve && !isFullscreenMonitor)
                }
                .onChange(of: rootGeo.size) { _, newSize in
                    isWideContainer = newSize.width > newSize.height
                }
                .onChange(of: activeTab) { _, tab in
                    playerController.isCurveTabVisible = (tab == .sCurve && !isFullscreenMonitor)
                }
                .onChange(of: isFullscreenMonitor) { _, fullscreen in
                    playerController.isCurveTabVisible = (activeTab == .sCurve && !fullscreen)
                    if !fullscreen {
                        isFullscreenHUDHidden = false
                    }
                }
            }
            .background(Color.black)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(isFullscreenMonitor ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    openMediaMenu
                }

                ToolbarItem(placement: .principal) {
                    headerStatusBadge
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if isLandscape {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isPanelCollapsedInLandscape.toggle()
                            }
                        } label: {
                            Image(systemName: isPanelCollapsedInLandscape ? "sidebar.right" : "rectangle.expand.vertical")
                        }
                    }

                    monitorToolsMenu

                    Button {
                        Task { await playerController.captureAndSaveStillFrame() }
                    } label: {
                        Image(systemName: "camera")
                    }
                    .disabled(playerController.currentAsset == nil)

                    Menu {
                        Button("Reset Grading", role: .destructive) {
                            playerController.settings.resetAll()
                        }
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }

                    Button {
                        isShowingExportSheet = true
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                            .fontWeight(.semibold)
                    }
                    .disabled(playerController.currentAsset == nil)
                }
            }
        }
        .photosPicker(
            isPresented: $isShowingPhotosPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: 25,
            matching: .videos,
            photoLibrary: .shared()
        )
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            resetZoom()
            Task {
                await playerController.loadFromPhotosPicker(newItems)
            }
        }
        .fileImporter(
            isPresented: $isShowingVideoImporter,
            allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                if !urls.isEmpty {
                    resetZoom()
                    Task { await playerController.loadFromFilesApp(urls) }
                }
            case .failure(let error):
                alertMessage = error.localizedDescription
            }
        }
        .fileImporter(
            isPresented: $isShowingCubeImporter,
            allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data, .plainText, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let imported = try lutStore.importCubeLUT(from: url, category: pendingCubeCategory)
                    if pendingCubeCategory == .conversion709 {
                        playerController.settings.selectedConversionLUTId = imported.id
                    } else {
                        playerController.settings.selectedCreativeLUTId = imported.id
                    }
                } catch {
                    alertMessage = error.localizedDescription
                }
            case .failure(let error):
                alertMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: $isShowingExportSheet) {
            ExportSheetView(controller: playerController, lutStore: lutStore)
        }
        .onChange(of: playerController.loadErrorMessage) { _, msg in
            if let msg { alertMessage = msg }
        }
        .onChange(of: playerController.statusToastMessage) { _, msg in
            guard msg != nil else { return }
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if playerController.statusToastMessage == msg {
                    playerController.statusToastMessage = nil
                }
            }
        }
        .alert("Notice", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var effectiveZoom: CGFloat {
        max(1.0, min(5.0, zoomScale * liveZoomMultiplier))
    }

    private func resetZoom() {
        withAnimation(.easeOut(duration: 0.2)) {
            zoomScale = 1.0
            liveZoomMultiplier = 1.0
            panOffset = .zero
            lastPanOffset = .zero
        }
    }

    private func clampedPan(_ offset: CGSize, in size: CGSize, scale: CGFloat) -> CGSize {
        let maxX = max(0, size.width * (scale - 1.0) * 0.5)
        let maxY = max(0, size.height * (scale - 1.0) * 0.5)
        return CGSize(
            width: max(-maxX, min(maxX, offset.width)),
            height: max(-maxY, min(maxY, offset.height))
        )
    }

    private var playerStageView: some View {
        VStack(spacing: 0) {
            videoMonitorCanvas
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            TransportControlsView(controller: playerController)
        }
    }

    private var videoMonitorCanvas: some View {
        GeometryReader { stageGeo in
            ZStack {
                Color(white: 0.04)

                if playerController.assetInfo != nil {
                    ZStack {
                        MetalVideoView(playerController: playerController)

                        if frameGuidePreset != .none {
                            FrameGuidesOverlayView(
                                preset: frameGuidePreset,
                                videoSize: videoAspectSize
                            )
                        }

                        if playerController.settings.isSplitScreenEnabled
                            && !playerController.settings.isBypassed
                            && !playerController.isPeekingOriginal {
                            VideoComparisonOverlay(
                                splitPosition: $playerController.settings.splitPosition,
                                videoSize: videoAspectSize,
                                isZoomed: effectiveZoom > 1.02
                            )
                        }
                    }
                    .scaleEffect(effectiveZoom)
                    .offset(panOffset)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { value in
                                guard effectiveZoom > 1.02 else { return }
                                let proposed = CGSize(
                                    width: lastPanOffset.width + value.translation.width,
                                    height: lastPanOffset.height + value.translation.height
                                )
                                panOffset = clampedPan(proposed, in: stageGeo.size, scale: effectiveZoom)
                            }
                            .onEnded { _ in
                                lastPanOffset = panOffset
                            }
                    )
                    .simultaneousGesture(
                        MagnificationGesture()
                            .onChanged { value in
                                liveZoomMultiplier = value
                                panOffset = clampedPan(panOffset, in: stageGeo.size, scale: effectiveZoom)
                            }
                            .onEnded { value in
                                let next = max(1.0, min(5.0, zoomScale * value))
                                zoomScale = next
                                liveZoomMultiplier = 1.0
                                if next <= 1.02 {
                                    resetZoom()
                                } else {
                                    panOffset = clampedPan(panOffset, in: stageGeo.size, scale: next)
                                    lastPanOffset = panOffset
                                }
                            }
                    )
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.22)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onChanged { value in
                                guard !playerController.settings.isSplitScreenEnabled,
                                      effectiveZoom <= 1.02 else { return }
                                if case .second(true, _) = value {
                                    playerController.isPeekingOriginal = true
                                }
                            }
                            .onEnded { _ in
                                playerController.isPeekingOriginal = false
                            }
                    )
                    .onTapGesture(count: 2) {
                        if effectiveZoom > 1.05 {
                            resetZoom()
                        } else {
                            withAnimation(.easeOut(duration: 0.2)) {
                                zoomScale = 2.5
                                liveZoomMultiplier = 1.0
                            }
                        }
                    }
                    .onTapGesture(count: 1) {
                        guard isFullscreenMonitor else { return }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isFullscreenHUDHidden.toggle()
                        }
                    }

                    if !(isFullscreenMonitor && isFullscreenHUDHidden) {
                        monitorOverlayHUD
                    }
                } else {
                    emptyVideoPlaceholder
                }

                if playerController.isLoadingVideo {
                    ZStack {
                        Color.black.opacity(0.55)
                        ProgressView("Loading 10-bit footage…")
                            .tint(.blue)
                            .padding()
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .clipped()
        }
    }

    private var monitorOverlayHUD: some View {
        VStack {
            HStack(spacing: 6) {
                if playerController.isPeekingOriginal {
                    statusPill("ORIGINAL LOG (HOLD)", color: .red.opacity(0.88))
                } else if playerController.settings.isBypassed {
                    statusPill("ORIGINAL LOG (BYPASS)", color: .red.opacity(0.85))
                }
                if playerController.isFalseColorEnabled {
                    statusPill("FALSE COLOR", color: .purple.opacity(0.85))
                }
                if playerController.isZebraEnabled {
                    statusPill("ZEBRAS 96%+", color: .red.opacity(0.80))
                }
                if frameGuidePreset != .none {
                    statusPill(frameGuidePreset.shortLabel, color: .black.opacity(0.65))
                }
                if playerController.settings.anamorphicSqueeze > 1.01 {
                    statusPill(String(format: "%.2g× DESQUEEZE", playerController.settings.anamorphicSqueeze), color: .blue.opacity(0.85))
                }

                Spacer()

                if effectiveZoom > 1.02 {
                    Button {
                        resetZoom()
                    } label: {
                        Text(String(format: "%.1f× Reset", effectiveZoom))
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }

                if isFullscreenMonitor {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isFullscreenMonitor = false
                            isFullscreenHUDHidden = false
                        }
                    } label: {
                        Label("Exit", systemImage: "arrow.down.right.and.arrow.up.left")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            HStack(alignment: .bottom) {
                if playerController.scopeMode != .none {
                    HistogramOverlayView(
                        scopeMode: playerController.scopeMode,
                        histogram: playerController.histogram,
                        waveform: playerController.waveform
                    )
                }
                Spacer()
                if let toast = playerController.statusToastMessage {
                    Text(toast)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.blue.opacity(0.9), in: Capsule())
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(isFullscreenMonitor ? 18 : 10)
    }

    private func statusPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color, in: Capsule())
            .foregroundStyle(.white)
    }

    private var emptyVideoPlaceholder: some View {
        VStack(spacing: 14) {
            Image(systemName: "film.stack")
                .font(.system(size: 42))
                .foregroundStyle(.blue)

            VStack(spacing: 4) {
                Text("Log & LUT Player")
                    .font(.headline)
                Text("Load DJI D-Log / D-Log M or Sony S-Log2 / S-Log3 footage to preview Rec.709 conversion, S-Curves, and .cube LUTs in real time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            HStack(spacing: 10) {
                Button {
                    isShowingPhotosPicker = true
                } label: {
                    Label("Photos", systemImage: "photo.on.rectangle")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.blue, in: Capsule())
                        .foregroundStyle(.white)
                }

                Button {
                    isShowingVideoImporter = true
                } label: {
                    Label("Files / SD Card", systemImage: "folder")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.12), in: Capsule())
                        .foregroundStyle(.white)
                }
            }
        }
    }

    private var openMediaMenu: some View {
        Menu {
            Button {
                isShowingPhotosPicker = true
            } label: {
                Label("Choose from Photos (1+ Clips)", systemImage: "photo.on.rectangle")
            }

            Button {
                isShowingVideoImporter = true
            } label: {
                Label("Open from Files / SD Card", systemImage: "folder")
            }
        } label: {
            Label("Open", systemImage: "plus.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.blue)
        }
    }

    private var monitorToolsMenu: some View {
        Menu {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isFullscreenHUDHidden = false
                    isFullscreenMonitor = true
                }
            } label: {
                Label("Fullscreen Monitor", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .disabled(playerController.assetInfo == nil)

            Divider()

            Picker("Scope", selection: $playerController.scopeMode) {
                ForEach(ScopeMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }

            Toggle(isOn: $playerController.isFalseColorEnabled) {
                Label("False Color (IRE)", systemImage: "paintpalette")
            }

            Toggle(isOn: $playerController.isZebraEnabled) {
                Label("Clipping Zebras (96%+)", systemImage: "exclamationmark.triangle")
            }

            Divider()

            Picker("Frame Guides", selection: $frameGuidePreset) {
                ForEach(FrameGuidePreset.allCases) { preset in
                    Text(preset.rawValue).tag(preset)
                }
            }

            Picker("Anamorphic De-Squeeze", selection: $playerController.settings.anamorphicSqueeze) {
                Text("1.0× (Standard)").tag(1.0)
                Text("1.33× Anamorphic").tag(1.33)
                Text("1.5× Anamorphic").tag(1.5)
                Text("2.0× Anamorphic").tag(2.0)
            }
        } label: {
            Image(systemName: hasActiveMonitorTool ? "viewfinder.circle.fill" : "viewfinder.circle")
                .foregroundStyle(hasActiveMonitorTool ? .blue : .primary)
        }
    }

    @ViewBuilder
    private var headerStatusBadge: some View {
        if let info = playerController.assetInfo {
            HStack(spacing: 4) {
                Text(info.codecName)
                Text("•")
                Text(info.bitDepthLabel)
                    .foregroundStyle(info.is10Bit ? .blue : .secondary)
                Text("•")
                Text(info.fpsLabel)
            }
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.08), in: Capsule())
        } else {
            Text("D-Log Player")
                .font(.subheadline.weight(.semibold))
        }
    }

    private var videoAspectSize: CGSize? {
        guard let info = playerController.assetInfo else { return nil }
        let squeeze = playerController.settings.anamorphicSqueeze > 1.01 ? playerController.settings.anamorphicSqueeze : 1.0
        return CGSize(width: CGFloat(info.width) * squeeze, height: CGFloat(info.height))
    }

    private func beginCubeImport(category: LUTCategory) {
        pendingCubeCategory = category
        isShowingCubeImporter = true
    }
}
