import CoreTransferable
import Foundation
import Photos
import UniformTypeIdentifiers

/// A video chosen in the Photos picker, copied into the app's Imports folder so the queue can
/// read it whenever it likes.
nonisolated struct ImportedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            ImportedVideo(url: try MediaImporter.copyIntoImports(received.file))
        }
    }
}

/// Where videos and exports live on iPhone and iPad: inside the app's Documents folder, which
/// the Files app can browse.
nonisolated enum MediaImporter {
    static var importsDirectory: URL {
        let folder = URL.documentsDirectory.appending(path: "Imports", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Where saved projects go: Documents/Projects, next to Imports and Exports in the Files app.
    static var projectsDirectory: URL {
        let folder = URL.documentsDirectory.appending(path: "Projects", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// The file a project called `name` is saved to. A name that belongs to another project
    /// is numbered; `current`, the file being saved over, keeps its name.
    static func projectURL(named name: String, replacing current: URL?) -> URL {
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        var candidate = projectsDirectory.appending(path: "\(safe).\(CaptionProject.fileExtension)")
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path), candidate.standardizedFileURL != current?.standardizedFileURL {
            candidate = projectsDirectory.appending(path: "\(safe) \(n).\(CaptionProject.fileExtension)")
            n += 1
        }
        return candidate
    }

    /// Deletes a project kept in the Projects folder, and the copy of its video in Imports
    /// unless `isInUse` says a video in the queue is still playing it. A project kept
    /// somewhere else (iCloud Drive, another app) is left alone.
    static func deleteProject(_ entry: RecentProjects.Entry, isInUse: (URL) -> Bool) {
        guard let url = entry.file.resolve(), url.standardizedFileURL.path.hasPrefix(projectsDirectory.standardizedFileURL.path) else { return }
        if let contents = try? ProjectFile.read(url) {
            let video = contents.videoLength > 0 ? ProjectFile.mediaURL(for: contents.project) : contents.project.video.reference?.resolve()
            if let video, !isInUse(video) { discard(video) }
        }
        try? FileManager.default.removeItem(at: url)
    }

    /// Copies a file into Imports under its own name (numbered if that name is taken).
    static func copyIntoImports(_ source: URL) throws -> URL {
        let base = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
        var destination = importsDirectory.appending(path: "\(base).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = importsDirectory.appending(path: "\(base) \(n).\(ext)")
            n += 1
        }
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    /// Files handed over by the Files app or another app: copy them in while access is granted.
    static func importFiles(_ urls: [URL]) -> [URL] {
        var copied: [URL] = []
        for url in urls {
            if url.path.hasPrefix(importsDirectory.path) {
                copied.append(url)
                continue
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let destination = try? copyIntoImports(url) { copied.append(destination) }
        }
        return copied
    }

    static func saveToPhotos(_ url: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }

    /// Removes a video (and its exports) from the app's folders once it leaves the queue.
    static func discard(_ url: URL) {
        guard url.standardizedFileURL.path.hasPrefix(importsDirectory.standardizedFileURL.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

extension CaptionQueue {
    /// Files handed to the app: projects are opened where they are, videos are copied into Imports.
    func open(_ urls: [URL]) {
        for url in urls where Self.isProject(url) { openProject(url) }
        add(MediaImporter.importFiles(urls.filter { !Self.isProject($0) }))
    }
}
