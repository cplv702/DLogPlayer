import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var lutStore: LUTLibraryStore
    @StateObject private var playerController: VideoPlayerController

    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var activeTab: GradingTab = .conversion
    @State private var isShowingPhotosPicker = false
    @State private var isShowingVideoImporter = false
    @State private var isShowingCubeImporter = false
    @State private var pendingCubeCategory: LUTCategory = .creative
    @State private var isShowingExportSheet = false
    @State private var isPanelCollapsedInLandscape = false
    @State private var alertMessage: String?

    init() {
        let store = LUTLibraryStore()
        _lutStore = StateObject(wrappedValue: store)
        _playerController = StateObject(wrappedValue: VideoPlayerController(lutStore: store))
    }

    private var isLandscape: Bool {
        verticalSizeClass == .compact
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLandscape {
                    HStack(spacing: 0) {
                        playerStageView
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if !isPanelCollapsedInLandscape {
                            Divider().overlay(Color.white.opacity(0.1))
                            GradingControlsPanel(
                                settings: $playerController.settings,
                                lutStore: lutStore,
                                activeTab: $activeTab,
                                onRequestCubeImport: beginCubeImport
                            )
                            .frame(width: 340)
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        playerStageView
                            .frame(maxWidth: .infinity)
                            .frame(height: 310)

                        Divider().overlay(Color.white.opacity(0.1))

                        GradingControlsPanel(
                            settings: $playerController.settings,
                            lutStore: lutStore,
                            activeTab: $activeTab,
                            onRequestCubeImport: beginCubeImport
                        )
                    }
                }
            }
            .background(Color.black)
            .navigationBarTitleDisplayMode(.inline)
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
            selection: $selectedPhotoItem,
            matching: .videos,
            photoLibrary: .shared()
        )
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                await playerController.loadFromPhotosPicker(newItem)
            }
        }
        .fileImporter(
            isPresented: $isShowingVideoImporter,
            allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    Task { await playerController.loadFromFilesApp(url) }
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
        .alert("Notice", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var playerStageView: some View {
        VStack(spacing: 0) {
            ZStack {
                Color(white: 0.04)

                if playerController.assetInfo != nil {
                    MetalVideoView(playerController: playerController)

                    if playerController.settings.isSplitScreenEnabled && !playerController.settings.isBypassed {
                        VideoComparisonOverlay(
                            splitPosition: $playerController.settings.splitPosition,
                            videoSize: videoAspectSize
                        )
                    }

                    if playerController.settings.isBypassed {
                        VStack {
                            HStack {
                                Text("ORIGINAL LOG (BYPASS)")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color.red.opacity(0.85), in: Capsule())
                                    .foregroundStyle(.white)
                                Spacer()
                            }
                            Spacer()
                        }
                        .padding(10)
                    }
                } else {
                    emptyVideoPlaceholder
                }

                if playerController.isLoadingVideo {
                    ZStack {
                        Color.black.opacity(0.55)
                        ProgressView("Loading 10-bit footage…")
                            .tint(.orange)
                            .padding()
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            TransportControlsView(controller: playerController)
        }
    }

    private var emptyVideoPlaceholder: some View {
        VStack(spacing: 14) {
            Image(systemName: "film.stack")
                .font(.system(size: 42))
                .foregroundStyle(.orange)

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
                        .background(Color.orange, in: Capsule())
                        .foregroundStyle(.black)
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
                Label("Choose from Photos", systemImage: "photo.on.rectangle")
            }

            Button {
                isShowingVideoImporter = true
            } label: {
                Label("Open from Files / SD Card", systemImage: "folder")
            }
        } label: {
            Label("Open", systemImage: "plus.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
        }
    }

    @ViewBuilder
    private var headerStatusBadge: some View {
        if let info = playerController.assetInfo {
            HStack(spacing: 4) {
                Text(info.codecName)
                Text("•")
                Text(info.bitDepthLabel)
                    .foregroundStyle(info.is10Bit ? .orange : .secondary)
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
        return CGSize(width: info.width, height: info.height)
    }

    private func beginCubeImport(category: LUTCategory) {
        pendingCubeCategory = category
        isShowingCubeImporter = true
    }
}
