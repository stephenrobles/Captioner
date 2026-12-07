#if canImport(AppKit)
import AppKit
#endif
import Foundation
import Observation
import os
import UniformTypeIdentifiers

/// The videos dropped on the app, transcribed one at a time and exported one at a time.
@Observable
final class CaptionQueue {
    static let shared = CaptionQueue()

    private(set) var items: [CaptionItem] = []
    var selectedID: CaptionItem.ID?
    private(set) var exportPending: [CaptionItem.ID] = []
    private(set) var exportingItem: CaptionItem?
    private(set) var lastError: String?
    /// A project that couldn't be opened or saved, for an alert.
    var projectAlert: String?
    /// iPhone and iPad: a project waiting for its video to be pointed out.
    var missingVideo: MissingVideo?
    /// The project that was opened last, so the interface can show it.
    var openedProjectID: CaptionItem.ID?
    /// Projects being read or written right now (a large one with its video inside takes a moment).
    private(set) var openingProjects = 0
    private(set) var savingProjects = 0

    @ObservationIgnored private var transcribingItem: CaptionItem?
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    @ObservationIgnored private var batchOutputs: [URL] = []
    /// The pending exports that write the captions alone (transparent, no audio) instead of the captioned video.
    @ObservationIgnored private var captionsOnlyPending: Set<CaptionItem.ID> = []

    private var settings: AppSettings { AppSettings.shared }

    var selected: CaptionItem? {
        guard let selectedID else { return nil }
        return items.first { $0.id == selectedID }
    }

    var isExporting: Bool { exportingItem != nil || !exportPending.isEmpty }
    var readyItems: [CaptionItem] { items.filter { $0.status == .ready || $0.status == .exported } }

    static let acceptedTypes: [UTType] = [.movie]

    nonisolated static func isVideo(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) ?? (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType) else {
            return false
        }
        return type.conforms(to: .movie)
    }

    // MARK: - Adding and removing

    func add(_ urls: [URL]) {
        for project in urls where Self.isProject(project) { openProject(project) }
        let videos = urls.filter { !Self.isProject($0) && Self.isVideo($0) }
        var added: [CaptionItem] = []
        for url in videos where !items.contains(where: { $0.url == url }) {
            let item = CaptionItem(url: url, settings: settings)
            prepareForUndo(item)
            items.append(item)
            added.append(item)
        }
        if selectedID == nil { selectedID = added.first?.id }
        for item in added {
            Task {
                await item.load()
                pumpTranscription()
            }
        }
    }

    /// Before an undo or redo changes a video: finish the text being typed and bring the video
    /// to the front, so the change is never made out of sight.
    private func prepareForUndo(_ item: CaptionItem) {
        item.willRestore = { [weak self, weak item] in
            guard let self, let item else { return }
            Self.endTextEditing()
            if selectedID != item.id { selectedID = item.id }
        }
    }

    // MARK: - Watched folders

    /// Adds a video from a watched folder, or returns the queue's existing item for it.
    func addFromWatchedFolder(_ url: URL) -> CaptionItem? {
        if let existing = items.first(where: { $0.url == url }) { return existing }
        add([url])
        guard let item = items.first(where: { $0.url == url }) else { return nil }
        item.isFromWatchedFolder = true
        return item
    }

    /// Returns once `item` has captions; throws if it failed or was removed.
    func waitForCaptions(of item: CaptionItem) async throws {
        while true {
            guard items.contains(where: { $0 === item }) else { throw WatchError.removed }
            switch item.status {
            case .ready, .exported, .exporting: return
            case .failed(let message): throw WatchError.failed(message)
            case .waiting where item.source == .video && !item.isTranscribing && !item.hasCaptions:
                pumpTranscription()
            default: break
            }
            try await Task.sleep(for: .milliseconds(300))
        }
    }

    /// Exports `item` and returns the file once it is written.
    func exportAndWait(_ item: CaptionItem) async throws -> URL {
        item.exportedURL = nil
        export([item.id])
        while true {
            guard items.contains(where: { $0 === item }) else { throw WatchError.removed }
            switch item.status {
            case .exported:
                if let url = item.exportedURL { return url }
            case .failed(let message):
                throw WatchError.failed(message)
            case .ready where !exportPending.contains(item.id) && exportingItem !== item:
                throw CancellationError()
            default:
                break
            }
            try await Task.sleep(for: .milliseconds(300))
        }
    }

    func remove(_ ids: Set<CaptionItem.ID>) {
        for item in items where ids.contains(item.id) {
            item.cancelTranscription()
            item.forgetEdits()
            item.willRestore = nil
            if exportingItem === item { cancelExport() }
            item.flushProject()
            item.releaseAccess()
            // A video that was unpacked from its project can be unpacked again; don't keep the copy.
            if item.url.standardizedFileURL.path.hasPrefix(ProjectFile.mediaDirectory.standardizedFileURL.path) {
                try? FileManager.default.removeItem(at: item.url.deletingLastPathComponent())
            }
        }
        exportPending.removeAll { ids.contains($0) }
        captionsOnlyPending.subtract(ids)
        items.removeAll { ids.contains($0.id) }
        if let selectedID, ids.contains(selectedID) { self.selectedID = items.first?.id }
        pumpTranscription()
    }

    // MARK: - Dictionaries

    /// A dictionary's words changed: the videos using it take the new spellings. Videos
    /// edited by hand are left as they are unless `includingEdited`, since for them the
    /// change is made in place and cannot be undone by changing the dictionary back.
    func dictionaryChanged(_ id: UUID, includingEdited: Bool = false, except skipped: CaptionItem? = nil) {
        for item in items where item.dictionaryID == id && item !== skipped {
            item.applyDictionary(includingEdited: includingEdited)
        }
    }

    /// A dictionary was deleted: the videos that used it go back to what the engine heard.
    func dictionaryRemoved(_ id: UUID) {
        for item in items where item.dictionaryID == id { item.dictionaryID = nil }
    }

    /// Finishes whatever text box is being typed in, saving it, before an undo changes the captions.
    private static func endTextEditing() {
        #if os(macOS)
        if let window = NSApp.keyWindow, window.firstResponder is NSText { window.makeFirstResponder(nil) }
        #endif
    }

    func clearError() {
        lastError = nil
    }

    func clearFinished() {
        remove(Set(items.filter { $0.status == .exported }.map(\.id)))
    }

    // MARK: - Transcription

    func pumpTranscription() {
        if let current = transcribingItem, current.isTranscribing { return }
        transcribingItem = nil
        guard let next = items.first(where: { $0.status == .waiting && $0.source == .video }) else { return }
        transcribingItem = next
        next.startTranscription { [weak self, weak next] in
            self?.transcribingItem = nil
            self?.pumpTranscription()
            #if DEBUG
            // Development aid: CAPTIONER_DEBUG_DICTIONARY="Siobhan=Shavon|shiv on;Xcode=ex code" puts those words in a
            // dictionary called Capture and gives it to each video once its captions are ready.
            if let list = ProcessInfo.processInfo.environment["CAPTIONER_DEBUG_DICTIONARY"], let next, next.status == .ready {
                let settings = AppSettings.shared
                var dictionary = settings.dictionaries.first { $0.name == "Capture" } ?? settings.addDictionary(named: "Capture")
                for entry in list.split(separator: ";") {
                    let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
                    guard parts.count == 2 else { continue }
                    dictionary.add(write: parts[0], heard: parts[1].split(separator: "|").map(String.init))
                }
                settings.update(dictionary)
                next.dictionaryID = dictionary.id
                next.applyDictionary()
            }
            // Development aid: CAPTIONER_DEBUG_POSITIONS=3:0.2,6:0.5 starts a new position at the fourth and seventh
            // captions (counted from zero), with the captions 20% and 50% of the way down the frame.
            if let list = ProcessInfo.processInfo.environment["CAPTIONER_DEBUG_POSITIONS"], let next, next.status == .ready {
                for entry in list.split(separator: ",") {
                    let parts = entry.split(separator: ":")
                    guard parts.count == 2, let index = Int(parts[0]), let vertical = Double(parts[1]), next.captions.indices.contains(index) else { continue }
                    let caption = next.captions[index]
                    next.startPosition(at: caption.id)
                    let section = next.positionBreaks.sectionIndex(at: caption.start)
                    var placement = next.placement(inSection: section)
                    placement[next.orientation].vertical = vertical
                    next.setPlacement(placement, inSection: section)
                }
            }
            // Development aid: CAPTIONER_DEBUG_AUTOEXPORT=1 exports each video as soon as its captions are ready.
            // "2" exports twice in a row, to exercise exporting the same video again, and "captions"
            // exports the captions alone on a transparent background.
            if let mode = ProcessInfo.processInfo.environment["CAPTIONER_DEBUG_AUTOEXPORT"], ["1", "2", "captions"].contains(mode), let next, next.status == .ready {
                self?.export([next.id], captionsOnly: mode == "captions")
                if mode == "2" { self?.exportPending.append(next.id) }
            }
            if let next { self?.debugSaveProject(next) }
            #endif
        }
    }

    func transcribeAgain(_ item: CaptionItem) {
        item.cancelTranscription()
        item.source = .video
        item.status = .waiting
        if transcribingItem === item { transcribingItem = nil }
        pumpTranscription()
    }

    // MARK: - Export

    /// Queues the videos for export. `captionsOnly` writes `<name> Captions.mov` instead: the
    /// captions over a transparent background, with no audio and no watermark.
    func export(_ ids: [CaptionItem.ID], captionsOnly: Bool = false) {
        for id in ids where !exportPending.contains(id) && exportingItem?.id != id {
            if let item = items.first(where: { $0.id == id }), item.hasCaptions, !item.status.isBusy {
                // The sandbox only lets the app write where the user pointed it, so make sure
                // the destination is allowed before queueing; a cancelled panel skips the video.
                guard exportFolder(for: item, captionsOnly: captionsOnly) != nil else { continue }
                exportPending.append(id)
                if captionsOnly { captionsOnlyPending.insert(id) }
            }
        }
        pumpExport()
    }

    func exportAll() {
        export(items.filter { $0.hasCaptions && !$0.status.isBusy }.map(\.id))
    }

    func cancelExport() {
        exportTask?.cancel()
        exportTask = nil
        exportPending.removeAll()
        captionsOnlyPending.removeAll()
        if let item = exportingItem {
            item.status = item.hasCaptions ? .ready : .waiting
            item.exportProgress = 0
        }
        exportingItem = nil
    }

    /// Where `item` exports to, asking the user for access the first time a folder is needed.
    /// "Next to the original" needs one grant per folder; "a folder you choose" needs one folder.
    private func exportFolder(for item: CaptionItem, captionsOnly: Bool = false) -> URL? {
        #if !os(macOS)
        // iPhone and iPad: exports always go to the app's own Exports folder.
        return settings.exportFolder
        #else
        switch settings.exportLocation {
        case .folder:
            if let folder = settings.exportFolder { return folder }
            guard let picked = askForFolder(startingAt: nil, message: "Choose where Captioner saves exported videos. You can change this in Settings.", prompt: "Use Folder") else { return nil }
            settings.setExportFolder(picked)
            return picked
        case .nextToOriginal:
            // A video that was unpacked from its project exports beside the project.
            let original = item.preferredExportFolder ?? item.url.deletingLastPathComponent()
            if let granted = settings.grantedFolder(containing: original.appending(path: item.url.lastPathComponent)) { return granted }
            guard let picked = askForFolder(startingAt: original,
                                            message: "Captioner needs your permission to save “\(item.name) \(captionsOnly ? "Captions.mov" : "Captioned.mp4")” next to the original. Click Allow to use this folder.",
                                            prompt: "Allow") else { return nil }
            settings.grantFolder(picked)
            return picked
        }
        #endif
    }

    #if os(macOS)
    private func askForFolder(startingAt directory: URL?, message: String, prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = directory
        panel.prompt = prompt
        panel.message = message
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url
    }
    #endif

    private func pumpExport() {
        guard exportingItem == nil else { return }
        guard !exportPending.isEmpty else {
            #if os(macOS)
            if !batchOutputs.isEmpty, settings.revealOutputInFinder {
                NSWorkspace.shared.activateFileViewerSelecting(batchOutputs)
            }
            #endif
            batchOutputs = []
            return
        }
        let id = exportPending.removeFirst()
        guard let item = items.first(where: { $0.id == id }) else {
            pumpExport()
            return
        }
        if item.isDetectingSpeakers {
            // The captions are about to be colored by voice; export them once they are.
            exportPending.insert(id, at: 0)
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                pumpExport()
            }
            return
        }
        let captionsOnly = captionsOnlyPending.remove(id) != nil
        guard let composition = item.exportComposition(captionsOnly: captionsOnly) else {
            pumpExport()
            return
        }
        exportingItem = item
        item.status = .exporting
        item.exportProgress = 0
        guard let folder = exportFolder(for: item, captionsOnly: captionsOnly) else {
            exportingItem = nil
            item.status = .ready
            pumpExport()
            return
        }
        let accessing = folder.startAccessingSecurityScopedResource()
        let output = VideoExporter.outputURL(for: item.url, in: folder, captionsOnly: captionsOnly)
        let codec = settings.exportCodec
        let captionsOnlyFormat = captionsOnly ? settings.captionsOnlyFormat : nil
        let started = Date()
        exportTask = Task {
            defer { if accessing { folder.stopAccessingSecurityScopedResource() } }
            do {
                try await VideoExporter.export(sourceURL: item.url, composition: composition, to: output, codec: codec, captionsOnly: captionsOnlyFormat) { fraction in
                    Task { @MainActor in item.exportProgress = fraction }
                }
                item.exportedCaptionsOnly = captionsOnly
                item.exportedURL = output
                item.status = .exported
                // Watched-folder results announce themselves with a notification, not the Finder.
                if !item.isFromWatchedFolder { batchOutputs.append(output) }
                CaptionItem.log.notice("Exported \(item.name, privacy: .public) in \(Date().timeIntervalSince(started), format: .fixed(precision: 1))s")
            } catch is CancellationError {
                item.status = .ready
            } catch {
                if Task.isCancelled {
                    item.status = .ready
                } else {
                    item.status = .failed(error.localizedDescription)
                    lastError = "\(item.name): \(error.localizedDescription)"
                }
            }
            item.exportProgress = 0
            exportingItem = nil
            exportTask = nil
            pumpExport()
        }
    }

    // MARK: - Projects

    nonisolated static func isProject(_ url: URL) -> Bool {
        ProjectFile.isProject(url)
    }

    /// Opens a `.captioner` file: its video joins the queue with the captions, edits and look
    /// it was saved with. If the video can't be found, `missingVideo` asks for it.
    func openProject(_ url: URL) {
        let url = url.standardizedFileURL
        if let open = items.first(where: { $0.projectURL == url }) {
            selectedID = open.id
            openedProjectID = open.id
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        openingProjects += 1
        Task {
            defer {
                openingProjects -= 1
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let contents = try await Task.detached(priority: .userInitiated) { try ProjectFile.read(url) }.value
                if let open = items.first(where: { $0.projectID == contents.project.id && $0.projectURL != nil }) {
                    selectedID = open.id
                    openedProjectID = open.id
                } else if let video = try await ProjectFile.locateVideo(for: contents, projectAt: url) {
                    addProject(contents, at: url, video: video)
                } else {
                    let missing = MissingVideo(contents: contents, url: url)
                    #if os(macOS)
                    askForVideo(missing)
                    #else
                    missingVideo = missing
                    #endif
                }
            } catch {
                projectAlert = "“\(url.lastPathComponent)” couldn't be opened. \(error.localizedDescription)"
            }
        }
    }

    /// Opens a project from the recents list, dropping it from the list if its file is gone.
    func openRecent(_ entry: RecentProjects.Entry) {
        guard let url = entry.file.resolve() else {
            RecentProjects.shared.remove(entry.id)
            projectAlert = "“\(entry.name)” can't be found. It may have been moved or deleted."
            return
        }
        openProject(url)
    }

    /// Finishes opening a project whose video had to be pointed out.
    func locate(_ missing: MissingVideo, at video: URL) {
        missingVideo = nil
        let item = addProject(missing.contents, at: missing.url, video: video)
        item.videoWasRelocated()
    }

    @discardableResult
    private func addProject(_ contents: ProjectFile.Contents, at url: URL, video: URL) -> CaptionItem {
        let item = CaptionItem(url: video, settings: settings)
        prepareForUndo(item)
        item.holdAccess(to: url)
        item.holdAccess(to: video)
        item.restore(from: contents, at: url)
        items.append(item)
        selectedID = item.id
        openedProjectID = item.id
        RecentProjects.shared.note(item)
        Task {
            await item.load()
            // Again now that the video's length is known.
            RecentProjects.shared.note(item)
            pumpTranscription()
        }
        return item
    }

    #if DEBUG
    /// Development aid: CAPTIONER_DEBUG_SAVE_PROJECT=/path/name.captioner saves a video as a project
    /// as soon as it has captions; CAPTIONER_DEBUG_SAVE_INCLUDE=1 puts the video inside it.
    func debugSaveProject(_ item: CaptionItem) {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["CAPTIONER_DEBUG_SAVE_PROJECT"], item.hasCaptions, item.projectURL == nil else { return }
        Task {
            do {
                try await item.saveProject(to: URL(fileURLWithPath: path), includingVideo: env["CAPTIONER_DEBUG_SAVE_INCLUDE"] == "1")
                CaptionItem.log.notice("debug: saved project \(path, privacy: .public)")
            } catch {
                CaptionItem.log.error("debug: saving the project failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
    #endif

    /// Writes every project's pending changes; called as the app goes away.
    func flushProjects() {
        for item in items { item.flushProject() }
    }

    // MARK: - Panels

    #if os(macOS)
    func openPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = Self.acceptedTypes + [.captionerProject]
        panel.message = "Choose videos to caption, or Captioner projects to open."
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.captionerProject]
        panel.message = "Choose a Captioner project."
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    private func askForVideo(_ missing: MissingVideo) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = Self.acceptedTypes
        let name = missing.contents.project.video.fileName
        panel.message = "Captioner can't find “\(name)”, the video for the project “\(missing.url.deletingPathExtension().lastPathComponent)”. Choose it to open the project."
        panel.prompt = "Use This Video"
        if let path = missing.contents.project.video.path {
            panel.directoryURL = URL(fileURLWithPath: path).deletingLastPathComponent()
        }
        guard panel.runModal() == .OK, let video = panel.url else { return }
        locate(missing, at: video)
    }

    /// Saves `item` as a project. The first time, or with `saveAs`, asks where; after that
    /// changes save themselves and this only writes anything still pending.
    func saveProject(_ item: CaptionItem, saveAs: Bool = false) {
        if item.projectURL != nil, !saveAs {
            Task { await item.writeProject() }
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.captionerProject]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = (item.projectName ?? item.name) + "." + CaptionProject.fileExtension
        if let current = item.projectURL { panel.directoryURL = current.deletingLastPathComponent() }
        panel.message = "The project keeps this video's captions, timing and look so you can come back to them."
        let size = ByteCountFormatter.string(fromByteCount: item.videoByteCount, countStyle: .file)
        let include = NSButton(checkboxWithTitle: "Include the video in the project (\(size))", target: nil, action: nil)
        include.state = item.projectIncludesVideo ? .on : .off
        include.toolTip = "A project normally remembers where the video is. Including it makes one larger file you can move to another Mac, iPhone, iPad or Android phone."
        let accessory = NSStackView(views: [include])
        accessory.edgeInsets = NSEdgeInsets(top: 10, left: 20, bottom: 10, right: 20)
        panel.accessoryView = accessory
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let includeVideo = include.state == .on
        savingProjects += 1
        Task {
            defer { savingProjects -= 1 }
            do {
                try await item.saveProject(to: url, includingVideo: includeVideo)
            } catch {
                projectAlert = "The project couldn't be saved. \(error.localizedDescription)"
            }
        }
    }
    #endif
}

/// A project that was opened but whose video isn't where it was.
struct MissingVideo: Identifiable {
    let id = UUID()
    let contents: ProjectFile.Contents
    let url: URL

    var videoName: String { contents.project.video.fileName }
    var projectName: String { url.deletingPathExtension().lastPathComponent }
}

/// Why a queued video couldn't be finished on someone's behalf (watched folders on the Mac).
nonisolated enum WatchError: LocalizedError {
    case notAVideo
    case removed
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notAVideo: "This isn't a video Captioner can open."
        case .removed: "The video was removed from the queue before it finished."
        case .failed(let message): message
        }
    }
}
