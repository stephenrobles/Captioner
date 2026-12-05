import CoreGraphics
import Foundation
import ImageIO
import Observation
#if os(macOS)
import AppKit
#endif

/// The projects saved or opened most recently, newest first, for the File menu, the empty
/// window and the iPhone's home screen.
@Observable
final class RecentProjects {
    static let shared = RecentProjects()
    static let limit = 20

    nonisolated struct Entry: Codable, Identifiable, Hashable, Sendable {
        /// The project's own id, so a project that is saved again or moved stays one entry.
        var id: UUID
        var name: String
        var file: FileReference
        var date: Date
        var videoName: String
        var duration: Double
        var captionCount: Int
        var includesVideo: Bool

        /// "1:04 · 93 captions"
        var summary: String {
            var parts: [String] = []
            if duration > 0 { parts.append(TimeFormat.clock(duration)) }
            parts.append(captionCount == 1 ? "1 caption" : "\(captionCount) captions")
            if includesVideo { parts.append("video included") }
            return parts.joined(separator: " · ")
        }

        /// "clip.mp4 · 1:04 · 93 captions", where there is room for the video's name.
        var longSummary: String {
            videoName + " · " + summary
        }
    }

    private(set) var entries: [Entry] = []
    /// Bumped when a poster changes, so lists showing them redraw.
    private(set) var posterVersion = 0

    private let defaults = UserDefaults.standard
    #if DEBUG
    // Development aid: CAPTIONER_DEBUG_RECENTS=<name> keeps a separate list for test runs, so they
    // never show up in the real one (or in the Dock menu).
    private static let testList = ProcessInfo.processInfo.environment["CAPTIONER_DEBUG_RECENTS"]
    private static let key = testList.map { "recentProjects-\($0)" } ?? "recentProjects"
    #else
    private static let testList: String? = nil
    private static let key = "recentProjects"
    #endif

    private init() {
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
    }

    private static var posterDirectory: URL {
        let url = URL.applicationSupportDirectory.appending(path: "Captioner/Recent Projects\(testList.map { " \($0)" } ?? "")", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func posterURL(for id: UUID) -> URL {
        posterDirectory.appending(path: "\(id.uuidString).jpg")
    }

    /// Puts a saved project at the top of the list.
    func note(_ item: CaptionItem) {
        guard let url = item.projectURL else { return }
        let entry = Entry(id: item.projectID, name: url.deletingPathExtension().lastPathComponent, file: FileReference(url), date: Date(),
                          videoName: item.url.lastPathComponent, duration: item.duration, captionCount: item.captions.count,
                          includesVideo: item.projectIncludesVideo)
        let isNew = entries.first?.id != entry.id
        entries.removeAll { $0.id == entry.id || $0.file.path == entry.file.path }
        entries.insert(entry, at: 0)
        for dropped in entries.dropFirst(Self.limit) { try? FileManager.default.removeItem(at: Self.posterURL(for: dropped.id)) }
        entries = Array(entries.prefix(Self.limit))
        if let poster = item.projectPoster {
            try? poster.write(to: Self.posterURL(for: entry.id), options: .atomic)
            posterVersion += 1
        }
        persist()
        #if os(macOS)
        // The Dock menu and the system's own recent-documents lists.
        if isNew, Self.testList == nil { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
        #endif
    }

    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: Self.posterURL(for: id))
        persist()
    }

    func clear() {
        for entry in entries { try? FileManager.default.removeItem(at: Self.posterURL(for: entry.id)) }
        entries = []
        persist()
        #if os(macOS)
        if Self.testList == nil { NSDocumentController.shared.clearRecentDocuments(nil) }
        #endif
    }

    /// The project's poster frame, if one was saved.
    func poster(for entry: Entry) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(Self.posterURL(for: entry.id) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: Self.key) }
    }
}
