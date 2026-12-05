import PhotosUI
import SwiftUI
import Translation

/// The queue: every video added, with its progress, leading into the editor.
struct HomeView: View {
    @Environment(CaptionQueue.self) private var queue
    @Environment(AppState.self) private var appState
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var importingFiles = false
    @State private var showSettings = false
    @State private var isImporting = false
    @State private var importError: String?
    @State private var path: [CaptionItem.ID] = []
    /// The video the Files picker is being asked for when a project's own can't be found.
    @State private var locating: MissingVideo?

    private var recents: RecentProjects { RecentProjects.shared }

    /// Saved projects that aren't open in the list above.
    private var closedProjects: [RecentProjects.Entry] {
        let open = Set(queue.items.filter { $0.projectURL != nil }.map(\.projectID))
        return recents.entries.filter { !open.contains($0.id) }
    }

    var body: some View {
        @Bindable var queue = queue
        NavigationStack(path: $path) {
            Group {
                if queue.items.isEmpty && closedProjects.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .navigationTitle("Captioner")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if isImporting {
                        ProgressView()
                    }
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 20, matching: .videos) {
                        Image(systemName: "photo.badge.plus")
                    }
                    Button { importingFiles = true } label: { Image(systemName: "folder.badge.plus") }
                }
            }
            .navigationDestination(for: CaptionItem.ID.self) { id in
                if let item = queue.items.first(where: { $0.id == id }) {
                    EditorView(item: item)
                } else {
                    ContentUnavailableView("Video Removed", systemImage: "film")
                }
            }
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            importPicked(items)
        }
        .fileImporter(isPresented: $importingFiles, allowedContentTypes: locating == nil ? [.movie, .captionerProject] : [.movie],
                      allowsMultipleSelection: locating == nil) { result in
            let missing = locating
            locating = nil
            switch result {
            case .success(let urls):
                if let missing {
                    // The video a project was waiting for.
                    if let video = MediaImporter.importFiles(urls).first { queue.locate(missing, at: video) }
                } else {
                    queue.open(urls)
                }
            case .failure(let error): importError = error.localizedDescription
            }
        }
        .onChange(of: importingFiles) { _, showing in
            // The picker was closed without choosing a video for a waiting project.
            if !showing, locating != nil {
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    locating = nil
                }
            }
        }
        .onChange(of: queue.openedProjectID) { _, id in
            // A project was opened: show it.
            guard let id else { return }
            queue.openedProjectID = nil
            path = [id]
        }
        .alert("Video Not Found", isPresented: Binding(get: { queue.missingVideo != nil }, set: { if !$0 { queue.missingVideo = nil } }), presenting: queue.missingVideo) { missing in
            Button("Choose Video…") {
                locating = missing
                queue.missingVideo = nil
                // The picker can't come up until this alert has finished going away.
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    importingFiles = true
                }
            }
            Button("Cancel", role: .cancel) { queue.missingVideo = nil }
        } message: { missing in
            Text("“\(missing.videoName)”, the video for the project “\(missing.projectName)”, isn't on this device. Choose it in Files to open the project.")
        }
        .alert("Project", isPresented: Binding(get: { queue.projectAlert != nil }, set: { if !$0 { queue.projectAlert = nil } })) {
            Button("OK") { queue.projectAlert = nil }
        } message: {
            Text(queue.projectAlert ?? "")
        }
        .sheet(isPresented: $showSettings) { SettingsSheet() }
        #if DEBUG
        // Development aid: CAPTIONER_DEBUG_OPEN_RECENT=1 opens the newest recent project at launch.
        .task {
            if ProcessInfo.processInfo.environment["CAPTIONER_DEBUG_OPEN_RECENT"] != nil, let newest = recents.entries.first {
                queue.openRecent(newest)
            }
        }
        // Development aid: CAPTIONER_DEBUG_EDIT=1 opens the first video's editor as soon as it is in the queue.
        .task {
            guard ProcessInfo.processInfo.environment["CAPTIONER_DEBUG_EDIT"] != nil else { return }
            while queue.items.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
            if let first = queue.items.first { path = [first.id] }
        }
        #endif
        .alert("Couldn't Add Video", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK") { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .alert("Export Failed", isPresented: Binding(get: { queue.lastError != nil }, set: { if !$0 { queue.clearError() } })) {
            Button("OK") { queue.clearError() }
        } message: {
            Text(queue.lastError ?? "")
        }
        .translationTask(appState.translationRequest?.configuration) { session in
            await appState.performTranslation(with: session, queue: queue)
        }
    }

    private var list: some View {
        List {
            if queue.items.isEmpty {
                Section {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 20, matching: .videos) {
                        Label("Choose from Photos", systemImage: "photo.on.rectangle")
                    }
                    Button { importingFiles = true } label: {
                        Label("Choose from Files", systemImage: "folder")
                    }
                } header: {
                    Text("Add a Video")
                }
            } else {
                Section {
                    ForEach(queue.items) { item in
                        NavigationLink(value: item.id) {
                            QueueRowMobile(item: item)
                        }
                    }
                    .onDelete { offsets in
                        let removed = offsets.map { queue.items[$0] }
                        // A saved project keeps its video so it can be opened again.
                        let discard = removed.filter { $0.projectURL == nil }.map(\.url)
                        queue.remove(Set(removed.map(\.id)))
                        for url in discard { MediaImporter.discard(url) }
                    }
                }
            }
            if !closedProjects.isEmpty {
                Section {
                    ForEach(closedProjects) { entry in
                        Button { queue.openRecent(entry) } label: {
                            RecentProjectRowMobile(entry: entry)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        for entry in offsets.map({ closedProjects[$0] }) {
                            MediaImporter.deleteProject(entry) { video in queue.items.contains { $0.url.standardizedFileURL == video.standardizedFileURL } }
                            recents.remove(entry.id)
                        }
                    }
                } header: {
                    Text("Recent Projects")
                }
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Add a Video", systemImage: "captions.bubble")
        } description: {
            Text("Captioner listens to the speech in your video and burns in animated, word-by-word captions. Everything happens on this device.")
        } actions: {
            PhotosPicker(selection: $pickerItems, maxSelectionCount: 20, matching: .videos) {
                Label("Choose from Photos", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(.borderedProminent)
            Button { importingFiles = true } label: {
                Label("Choose from Files", systemImage: "folder")
            }
            .buttonStyle(.bordered)
        }
    }

    private func importPicked(_ items: [PhotosPickerItem]) {
        isImporting = true
        Task {
            var urls: [URL] = []
            for item in items {
                do {
                    if let video = try await item.loadTransferable(type: ImportedVideo.self) {
                        urls.append(video.url)
                    }
                } catch {
                    importError = error.localizedDescription
                }
            }
            pickerItems = []
            queue.add(urls)
            isImporting = false
        }
    }
}

struct QueueRowMobile: View {
    let item: CaptionItem

    var body: some View {
        HStack(spacing: 12) {
            statusIcon
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let progress {
                    ProgressView(value: progress)
                }
            }
            if item.projectURL != nil {
                Spacer(minLength: 0)
                Image(systemName: item.projectError != nil ? "exclamationmark.triangle" : "doc")
                    .font(.footnote)
                    .foregroundStyle(item.projectError != nil ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
                    .accessibilityLabel(item.projectError != nil ? "Project couldn't be saved" : "Saved as a project")
            }
        }
        .padding(.vertical, 2)
    }

    private var progress: Double? {
        switch item.status {
        case .transcribing: item.job?.phase == .downloading ? item.job?.downloadProgress : item.job?.progress
        case .exporting: item.exportProgress
        default: nil
        }
    }

    private var subtitle: String {
        let length = item.duration > 0 ? TimeFormat.clock(item.duration) : ""
        switch item.status {
        case .loading: return "Reading…"
        case .waiting: return "Waiting"
        case .transcribing: return "Generating captions…"
        case .ready: return [length, "\(item.captions.count) captions", item.translation != nil ? TranslationCatalog.name(Locale.Language(identifier: item.translation!.targetIdentifier)) : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        case .exporting: return "Exporting…"
        case .exported: return "Exported"
        case .failed(let message): return message
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch item.status {
        case .loading, .waiting:
            Image(systemName: "clock").foregroundStyle(.secondary)
        case .transcribing, .exporting:
            ProgressView()
        case .ready:
            Image(systemName: "captions.bubble").foregroundStyle(Color.accentColor)
        case .exported:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}
