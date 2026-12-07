import SwiftUI
import Translation

struct MainView: View {
    @Environment(CaptionQueue.self) private var queue
    @Environment(AppState.self) private var appState
    @State private var dropTargeted = false
    #if DEBUG
    @State private var columns: NavigationSplitViewVisibility = ProcessInfo.processInfo.environment["CAPTIONER_SNAPSHOT_SIDEBAR"] == "hidden" ? .detailOnly : .all
    #else
    @State private var columns: NavigationSplitViewVisibility = .all
    #endif

    var body: some View {
        @Bindable var appState = appState
        @Bindable var queue = queue
        NavigationSplitView(columnVisibility: $columns) {
            QueueSidebarView()
                .navigationSplitViewColumnWidth(min: 210, ideal: 250, max: 340)
        } detail: {
            // A GeometryReader at the column root keeps the column's minimum size at zero, so the
            // content's own minimum sizes never feed back into the split view's layout.
            GeometryReader { geometry in
                Group {
                    if let item = queue.selected {
                        ItemDetailView(item: item)
                            .id(item.id)
                    } else {
                        DropZoneView(onChoose: queue.openPanel, onOpenProject: queue.openProjectPanel, onOpenRecent: queue.openRecent)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
            }
        }
        .inspector(isPresented: $appState.showInspector) {
            GeometryReader { geometry in
                Group {
                    if let item = queue.selected {
                        InspectorView(item: item)
                            .id(item.id)
                    } else {
                        ContentUnavailableView("No Video Selected", systemImage: "captions.bubble",
                                               description: Text("Add a video to choose its caption style."))
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
            }
            .inspectorColumnWidth(min: 300, ideal: 350, max: 440)
        }
        .toolbar { toolbarContent }
        .dropDestination(for: URL.self) { urls, _ in
            let accepted = urls.filter { CaptionQueue.isVideo($0) || CaptionQueue.isProject($0) }
            guard !accepted.isEmpty else { return false }
            queue.add(accepted)
            return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .translationTask(appState.translationRequest?.configuration) { session in
            await appState.performTranslation(with: session, queue: queue)
        }
        .sheet(isPresented: $appState.showGallery) {
            if let item = queue.selected {
                StyleGalleryView(item: item)
            }
        }
        .alert("Project", isPresented: Binding(get: { queue.projectAlert != nil }, set: { if !$0 { queue.projectAlert = nil } })) {
            Button("OK") { queue.projectAlert = nil }
        } message: {
            Text(queue.projectAlert ?? "")
        }
        .alert("Export Failed", isPresented: Binding(get: { queue.lastError != nil }, set: { if !$0 { queue.clearError() } })) {
            Button("OK") { queue.clearError() }
        } message: {
            Text(queue.lastError ?? "")
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { queue.openPanel() } label: {
                Label("Add Videos", systemImage: "plus")
            }
            .help("Add videos to the queue (⌘O)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if queue.isExporting {
                Button { queue.cancelExport() } label: {
                    Label("Stop Export", systemImage: "stop.circle")
                }
                .help("Stop exporting")
            }
            // Clicking exports the video as before; the arrow beside it has the captions-only export.
            Menu {
                Button("Export Video") { if let id = queue.selectedID { queue.export([id]) } }
                Button("Export Captions Only (Transparent)") { if let id = queue.selectedID { queue.export([id], captionsOnly: true) } }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            } primaryAction: {
                if let id = queue.selectedID { queue.export([id]) }
            }
            .disabled(!(queue.selected?.hasCaptions ?? false) || (queue.selected?.status.isBusy ?? true))
            .help("Export the selected video with captions (⌘E). Click the arrow to export the captions alone on a transparent background (⌥⌘E).")
            Button { queue.exportAll() } label: {
                Label("Export All", systemImage: "square.and.arrow.up.on.square")
            }
            .disabled(!queue.items.contains { $0.hasCaptions && !$0.status.isBusy })
            .help("Export every video that has captions (⇧⌘E)")
            Menu {
                Button(queue.selected?.projectURL == nil ? "Save Project…" : "Save Project") { if let item = queue.selected { queue.saveProject(item) } }
                    .disabled(queue.selected?.info == nil)
                Button("Save Project As…") { if let item = queue.selected { queue.saveProject(item, saveAs: true) } }
                    .disabled(queue.selected?.info == nil)
                Divider()
                Button("Open Project…") { queue.openProjectPanel() }
                if !RecentProjects.shared.entries.isEmpty {
                    Section("Recent Projects") {
                        ForEach(RecentProjects.shared.entries.prefix(10)) { entry in
                            Button(entry.name) { queue.openRecent(entry) }
                        }
                    }
                }
            } label: {
                Label("Project", systemImage: "doc")
            }
            .help("Save this video's captions as a project, or open one you saved (⌘S)")
            Button { AppSettings.shared.showTimeline.toggle() } label: {
                Label("Timeline", systemImage: "timeline.selection")
            }
            .help("Show or hide the timeline (⌥⌘T)")
            Button { appState.showInspector.toggle() } label: {
                Label("Inspector", systemImage: "sidebar.trailing")
            }
            .help("Show or hide the caption settings (⌥⌘I)")
        }
    }
}

/// The preview and the editable caption list for one video.
struct ItemDetailView: View {
    @Bindable var item: CaptionItem
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @State private var resizeStartHeight: Double?

    private var settings: AppSettings { AppSettings.shared }

    var body: some View {
        VStack(spacing: 0) {
            StatusBanner(item: item)
            HStack(spacing: 0) {
                PreviewView(item: item)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                CaptionListView(item: item)
                    .frame(width: 320)
            }
            if settings.showTimeline, item.info != nil {
                timelineHandle
                CaptionTimelineView(item: item)
                    .frame(height: settings.timelineHeight)
            }
        }
        .task(id: "\(item.id)-\(item.info == nil)") {
            let player = appState.player
            player.load(asset: item.asset, makeComposition: { item.makeComposition() }, duration: item.duration)
            item.onRenderChange = { player.refreshFrame() }
        }
        .onAppear { item.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in item.undoManager = manager }
        .onDisappear {
            item.onRenderChange = nil
        }
        #if DEBUG
        // Development aids for captures: CAPTIONER_DEBUG_TIMELINE=0 hides the timeline, CAPTIONER_DEBUG_STYLE=<preset id>
        // and CAPTIONER_DEBUG_WATERMARK=/path/logo.png set the look, and CAPTIONER_DEBUG_SEEK=<seconds> parks the player
        // there once the video is loaded.
        .onAppear {
            if let flag = ProcessInfo.processInfo.environment["CAPTIONER_DEBUG_TIMELINE"] { settings.showTimeline = flag != "0" }
        }
        .task(id: item.info == nil) {
            guard item.info != nil else { return }
            let env = ProcessInfo.processInfo.environment
            // The watermark goes on at once, so that it is there before CAPTIONER_DEBUG_AUTOEXPORT fires.
            if let path = env["CAPTIONER_DEBUG_WATERMARK"], let name = try? WatermarkLibrary.add(URL(fileURLWithPath: path)) {
                item.watermark.fileName = name
            }
            try? await Task.sleep(for: .milliseconds(800))
            if let id = env["CAPTIONER_DEBUG_STYLE"], let preset = CaptionStyle.preset(id: id) { item.style = preset }
            if let seconds = env["CAPTIONER_DEBUG_SEEK"].flatMap(Double.init) { appState.player.seek(to: seconds) }
            // CAPTIONER_DEBUG_SHEET=gallery opens the style gallery, for captures.
            if env["CAPTIONER_DEBUG_SHEET"] == "gallery" { appState.showGallery = true }
            // CAPTIONER_DEBUG_KEYS=l,l,k presses those keys one second apart (space, left, right, up, down or a letter).
            if let keys = env["CAPTIONER_DEBUG_KEYS"] { await KeyboardController.shared.debugPress(keys) }
        }
        // Development aid: CAPTIONER_DEBUG_TRANSLATE=es translates each video as soon as its captions are ready.
        .onChange(of: item.status) { _, status in
            if status == .ready, item.translation == nil, let code = ProcessInfo.processInfo.environment["CAPTIONER_DEBUG_TRANSLATE"] {
                appState.translate(item, to: Locale.Language(identifier: code))
            }
        }
        #endif
    }
}

extension ItemDetailView {
    /// The divider above the timeline, which drags to change the timeline's height.
    private var timelineHandle: some View {
        Divider()
            .frame(height: 5)
            .background(Color.clear)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active: NSCursor.resizeUpDown.set()
                case .ended: NSCursor.arrow.set()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if resizeStartHeight == nil { resizeStartHeight = settings.timelineHeight }
                        settings.timelineHeight = min(260, max(90, (resizeStartHeight ?? 130) - value.translation.height))
                    }
                    .onEnded { _ in resizeStartHeight = nil }
            )
    }
}

/// A slim bar above the preview showing what is happening to the video.
struct StatusBanner: View {
    let item: CaptionItem
    @Environment(CaptionQueue.self) private var queue

    var body: some View {
        Group {
            switch item.status {
            case .loading:
                row(icon: "clock", text: "Reading video…", progress: nil)
            case .waiting:
                row(icon: "clock", text: item.source == .video ? "Waiting to generate captions…" : "Choose a subtitle file in the inspector.", progress: nil)
            case .transcribing:
                if let job = item.job {
                    row(icon: "waveform", text: job.phase == .downloading ? job.status : (job.liveText.isEmpty ? job.status : job.liveText),
                        progress: job.phase == .downloading ? job.downloadProgress : job.progress) {
                        Button("Cancel") { item.cancelTranscription(); queue.pumpTranscription() }
                            .controlSize(.small)
                    }
                }
            case .exporting:
                row(icon: "square.and.arrow.up", text: "Exporting…", progress: item.exportProgress) {
                    Button("Stop") { queue.cancelExport() }
                        .controlSize(.small)
                }
            case .exported:
                row(icon: "checkmark.circle.fill", text: "Exported \(item.exportedURL?.lastPathComponent ?? "")", progress: nil) {
                    if let url = item.exportedURL {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            .controlSize(.small)
                    }
                }
            case .failed(let message):
                row(icon: "exclamationmark.triangle.fill", text: message, progress: nil) {
                    Button("Try Again") { queue.transcribeAgain(item) }
                        .controlSize(.small)
                }
            case .ready:
                EmptyView()
            }
        }
        .animation(.default, value: item.status)
    }

    private func row<Trailing: View>(icon: String, text: String, progress: Double?, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
                Text(text)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .foregroundStyle(.secondary)
                Spacer()
                if let progress {
                    Text("\(Int(progress * 100))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                trailing()
            }
            .font(.callout)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            if let progress {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
            }
            Divider()
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
