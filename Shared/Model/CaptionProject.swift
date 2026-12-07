import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated extension UTType {
    /// A saved Captioner project (`.captioner`).
    static let captionerProject = UTType(exportedAs: "fm.beard.captioner.project", conformingTo: .data)
}

nonisolated extension CodingUserInfoKey {
    /// Set while a project file is being written: types whose saved form differs between
    /// Captioner's apps (the font choice) write the shared form described in Docs/ProjectFormat.md.
    static let projectFile = CodingUserInfoKey(rawValue: "fm.beard.captioner.projectFile")!
}

/// One video's work as it is saved in a `.captioner` file: where the video is, its captions
/// and every setting that shapes them. The same file opens in Captioner on the Mac, iPhone,
/// iPad and Android; Docs/ProjectFormat.md is the reference for the format.
nonisolated struct CaptionProject: Codable, Sendable {
    static let formatName = "fm.beard.captioner.project"
    static let currentVersion = 1
    static let fileExtension = "captioner"

    /// Which app wrote the file.
    struct AppInfo: Codable, Sendable {
        var platform: String
        var version: String
        var build: String

        static var current: AppInfo {
            let info = Bundle.main.infoDictionary ?? [:]
            #if os(macOS)
            let platform = "macOS"
            #else
            let platform = "iOS"
            #endif
            return AppInfo(platform: platform, version: info["CFBundleShortVersionString"] as? String ?? "", build: info["CFBundleVersion"] as? String ?? "")
        }
    }

    /// The video the captions belong to. `embedded` means its bytes are at the start of the
    /// project file; otherwise the file only says where the video was when the project was saved.
    struct Video: Codable, Sendable {
        var fileName: String
        var byteCount: Int64
        var duration: Double
        var width: Int
        var height: Int
        var embedded: Bool
        /// Where the video was on the device that saved the project.
        var path: String?
        /// The same place relative to the home folder, which survives the folder itself moving
        /// (an iPhone app's container, a different user name).
        var homePath: String?
        /// An Apple bookmark for the video, which follows it when it is renamed or moved.
        var bookmark: Data?

        var reference: FileReference? {
            guard let path else { return nil }
            return FileReference(path: path, homePath: homePath, bookmark: bookmark)
        }
    }

    /// Where the captions came from: the video's own speech, or a subtitle file.
    struct Source: Codable, Sendable {
        var kind: String
        var name: String?
    }

    struct Translation: Codable, Sendable {
        /// The language the captions were translated into ("es", "zh-Hans", "pt-BR").
        var target: String
        var originalWords: [TranscriptWord]
        var originalCaptions: [Caption]
        /// Whether the original captions had been edited by hand before they were translated.
        var originalEdited: Bool?
    }

    struct Speakers: Codable, Sendable {
        /// "off", "automatic", or the number of voices to look for: "2", "3", "4".
        var mode: String
        /// How many voices the last detection found.
        var count: Int

        init(mode: SpeakerMode, count: Int) {
            switch mode {
            case .off: self.mode = "off"
            case .automatic: self.mode = "automatic"
            case .count(let n): self.mode = String(n)
            }
            self.count = count
        }

        var speakerMode: SpeakerMode {
            switch mode {
            case "automatic": .automatic
            case "2", "3", "4": .count(Int(mode) ?? 2)
            default: .off
            }
        }
    }

    /// The watermark's settings, with the picture itself so the project shows it on any device.
    struct Watermark: Codable, Sendable {
        var fileName: String?
        var opacity: Double
        var width: Double
        var position: WatermarkPosition
        var margin: Double
        var image: Data?
    }

    /// A file a project carries with it (a font added to Captioner).
    struct Attachment: Codable, Sendable {
        var fileName: String
        var data: Data
    }

    var format = Self.formatName
    var version = Self.currentVersion
    var app = AppInfo.current
    var id: UUID
    var created: Date
    var modified: Date
    var video: Video
    /// The spoken language, as a BCP 47 tag ("en-US").
    var language: String
    var source: Source
    /// The words as they were recognized (or imported, or translated): what Rebuild goes back to.
    var words: [TranscriptWord]
    var captions: [Caption]
    /// Whether the captions were edited by hand, so a style change no longer regroups them.
    var edited: Bool
    var translation: Translation?
    var speakers: Speakers
    var style: CaptionStyle
    var placement: PlacementSettings
    var text: TextOptions
    var watermark: Watermark
    /// The font file, when the style uses one that was added to Captioner.
    var fontFile: Attachment?
    /// A small JPEG of the video for lists of projects.
    var poster: Data?
    /// Where the caption position changes during the video, in time order; absent when the
    /// video has one position. Before the first break, `placement` applies.
    var positions: [PositionBreak]?
    /// The user dictionary the video used, by id. Dictionaries belong to a device's settings:
    /// its spellings are already in the captions, and a device without it carries on with none.
    var dictionary: UUID?

    private enum CodingKeys: String, CodingKey {
        case format, version, app, id, created, modified, video, language, source, words, captions, edited
        case translation, speakers, style, placement, text, watermark, fontFile, poster, positions, dictionary
    }

    init(id: UUID, created: Date, modified: Date, video: Video, language: String, source: Source, words: [TranscriptWord], captions: [Caption],
         edited: Bool, translation: Translation?, speakers: Speakers, style: CaptionStyle, placement: PlacementSettings, text: TextOptions,
         watermark: Watermark, fontFile: Attachment?, poster: Data?) {
        self.id = id
        self.created = created
        self.modified = modified
        self.video = video
        self.language = language
        self.source = source
        self.words = words
        self.captions = captions
        self.edited = edited
        self.translation = translation
        self.speakers = speakers
        self.style = style
        self.placement = placement
        self.text = text
        self.watermark = watermark
        self.fontFile = fontFile
        self.poster = poster
    }

    /// Reads leniently: a file from another platform or a later 1.x may leave out anything
    /// that has a sensible default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? Self.formatName
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        guard format == Self.formatName else { throw ProjectError.notAProject }
        guard version <= Self.currentVersion else { throw ProjectError.newerVersion }
        app = try c.decodeIfPresent(AppInfo.self, forKey: .app) ?? AppInfo(platform: "", version: "", build: "")
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        modified = try c.decodeIfPresent(Date.self, forKey: .modified) ?? created
        video = try c.decode(Video.self, forKey: .video)
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? Locale.current.identifier(.bcp47)
        source = try c.decodeIfPresent(Source.self, forKey: .source) ?? Source(kind: "video", name: nil)
        words = try c.decodeIfPresent([TranscriptWord].self, forKey: .words) ?? []
        captions = try c.decodeIfPresent([Caption].self, forKey: .captions) ?? []
        edited = try c.decodeIfPresent(Bool.self, forKey: .edited) ?? false
        translation = try c.decodeIfPresent(Translation.self, forKey: .translation)
        speakers = try c.decodeIfPresent(Speakers.self, forKey: .speakers) ?? Speakers(mode: .off, count: 0)
        style = try c.decodeIfPresent(CaptionStyle.self, forKey: .style) ?? .default
        placement = try c.decodeIfPresent(PlacementSettings.self, forKey: .placement) ?? .default
        text = try c.decodeIfPresent(TextOptions.self, forKey: .text) ?? .default
        watermark = try c.decodeIfPresent(Watermark.self, forKey: .watermark)
            ?? Watermark(fileName: nil, opacity: WatermarkSettings.default.opacity, width: WatermarkSettings.default.width,
                         position: WatermarkSettings.default.position, margin: WatermarkSettings.default.margin, image: nil)
        fontFile = try c.decodeIfPresent(Attachment.self, forKey: .fontFile)
        poster = try c.decodeIfPresent(Data.self, forKey: .poster)
        positions = try c.decodeIfPresent([PositionBreak].self, forKey: .positions)
        dictionary = try c.decodeIfPresent(UUID.self, forKey: .dictionary)
    }

    /// The file's JSON: one line, dates in ISO 8601, binary values in Base64.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.userInfo[.projectFile] = true
        return try encoder.encode(self)
    }

    static func decoded(from data: Data) throws -> CaptionProject {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(CaptionProject.self, from: data)
        } catch let error as ProjectError {
            throw error
        } catch {
            throw ProjectError.unreadable(String(describing: error))
        }
    }
}

nonisolated enum ProjectError: LocalizedError {
    case notAProject
    case newerVersion
    case unreadable(String)
    case videoMissing(String)
    case videoUnreadable

    var errorDescription: String? {
        switch self {
        case .notAProject: "This file isn't a Captioner project."
        case .newerVersion: "This project was saved by a newer version of Captioner. Update Captioner to open it."
        case .unreadable: "The project file is damaged and can't be read."
        case .videoMissing(let name): "The video “\(name)” couldn't be found."
        case .videoUnreadable: "The video inside the project couldn't be read."
        }
    }
}

/// A file somewhere else on the device, remembered three ways so it can be found again after
/// it moves: a bookmark, its place under the home folder, and its full path.
nonisolated struct FileReference: Codable, Hashable, Sendable {
    var path: String
    var homePath: String?
    var bookmark: Data?

    init(path: String, homePath: String?, bookmark: Data?) {
        self.path = path
        self.homePath = homePath
        self.bookmark = bookmark
    }

    init(_ url: URL) {
        let url = url.standardizedFileURL
        path = url.path
        let home = URL.homeDirectory.standardizedFileURL.path
        homePath = url.path.hasPrefix(home + "/") ? String(url.path.dropFirst(home.count + 1)) : nil
        #if os(macOS)
        bookmark = (try? url.bookmarkData(options: .withSecurityScope)) ?? (try? url.bookmarkData())
        #else
        bookmark = try? url.bookmarkData()
        #endif
    }

    /// The file's location now, or nil when it is gone or out of reach. The caller should call
    /// `startAccessingSecurityScopedResource()` on the result before reading it.
    func resolve() -> URL? {
        var candidates: [URL] = []
        if let bookmark {
            var stale = false
            #if os(macOS)
            if let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &stale) {
                candidates.append(url)
            } else if let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) {
                candidates.append(url)
            }
            #else
            if let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) { candidates.append(url) }
            #endif
        }
        if let homePath { candidates.append(URL.homeDirectory.appending(path: homePath)) }
        candidates.append(URL(fileURLWithPath: path))
        for url in candidates {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if FileManager.default.isReadableFile(atPath: url.path) { return url }
        }
        return nil
    }
}

/// Reading and writing `.captioner` files.
///
/// A project that points to its video is plain JSON. A project that includes the video is the
/// video's bytes, then the JSON, then the JSON's length as eight big-endian bytes, then the
/// eight bytes "CAPTNRPJ". Keeping the video first means saving again only rewrites the end.
nonisolated enum ProjectFile {
    static let magic = Data("CAPTNRPJ".utf8)
    private static let trailerLength: UInt64 = 16
    /// No project's JSON is anywhere near this; it guards against reading a stray file whole.
    private static let maximumJSONLength: UInt64 = 512 * 1024 * 1024

    struct Contents: Sendable {
        var project: CaptionProject
        /// How many bytes of video the file starts with; 0 when it holds none.
        var videoLength: UInt64
    }

    static func isProject(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == CaptionProject.fileExtension
    }

    static func read(_ url: URL) throws -> Contents {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        if size >= trailerLength {
            try handle.seek(toOffset: size - trailerLength)
            let trailer = try handle.read(upToCount: Int(trailerLength)) ?? Data()
            if trailer.count == Int(trailerLength), trailer.suffix(8) == magic {
                let length = trailer.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                guard length <= size - trailerLength, length <= maximumJSONLength else { throw ProjectError.unreadable("bad length") }
                let start = size - trailerLength - length
                try handle.seek(toOffset: start)
                let json = try handle.read(upToCount: Int(length)) ?? Data()
                return Contents(project: try CaptionProject.decoded(from: json), videoLength: start)
            }
        }
        guard size <= maximumJSONLength else { throw ProjectError.notAProject }
        try handle.seek(toOffset: 0)
        let json = try handle.readToEnd() ?? Data()
        return Contents(project: try CaptionProject.decoded(from: json), videoLength: 0)
    }

    private static func trailer(forJSONOfLength length: Int) -> Data {
        var data = Data()
        var value = UInt64(length).bigEndian
        withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        data.append(magic)
        return data
    }

    /// Writes a project that points to its video: the JSON alone.
    static func write(_ json: Data, to url: URL) throws {
        do {
            try json.write(to: url, options: .atomic)
        } catch {
            // A file in another app's storage may not allow the swap an atomic write ends with.
            try json.write(to: url)
        }
    }

    /// Writes a project with `video` inside it. The file is built somewhere it can be swapped in
    /// from, so a failed copy never leaves half a project behind. Where no such place can be
    /// used (a sandboxed app is only given the one file the person named), it is written in place.
    static func write(_ json: Data, embedding video: URL, to url: URL) throws {
        let fileManager = FileManager.default
        func append(to file: URL) throws {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: json)
            try handle.write(contentsOf: trailer(forJSONOfLength: json.count))
            try handle.synchronize()
        }
        do {
            let folder = try fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
            defer { try? fileManager.removeItem(at: folder) }
            let temporary = folder.appending(path: url.lastPathComponent)
            try fileManager.copyItem(at: video, to: temporary)
            try append(to: temporary)
            if fileManager.fileExists(atPath: url.path) {
                _ = try fileManager.replaceItemAt(url, withItemAt: temporary)
            } else {
                try fileManager.moveItem(at: temporary, to: url)
            }
        } catch {
            // In place: the video's bytes, then the rest.
            guard video.standardizedFileURL != url.standardizedFileURL else { throw error }
            let input = try FileHandle(forReadingFrom: video)
            defer { try? input.close() }
            guard fileManager.createFile(atPath: url.path, contents: nil) else { throw error }
            let output = try FileHandle(forWritingTo: url)
            do {
                try output.truncate(atOffset: 0)
                while let chunk = try input.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty {
                    try output.write(contentsOf: chunk)
                }
                try output.close()
                try append(to: url)
            } catch {
                try? output.close()
                throw error
            }
        }
    }

    /// Saves over a project that includes its video without copying the video again: everything
    /// after the first `videoLength` bytes is replaced.
    static func rewrite(_ json: Data, in url: URL, keepingVideoOfLength videoLength: UInt64) throws {
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        guard try handle.seekToEnd() >= videoLength else { throw ProjectError.videoUnreadable }
        try handle.truncate(atOffset: videoLength)
        try handle.seekToEnd()
        try handle.write(contentsOf: json)
        try handle.write(contentsOf: trailer(forJSONOfLength: json.count))
        try handle.synchronize()
    }

    /// The folder videos taken out of projects are kept in so they can be played.
    static var mediaDirectory: URL {
        #if os(macOS)
        URL.applicationSupportDirectory.appending(path: "Captioner/Project Media", directoryHint: .isDirectory)
        #else
        URL.documentsDirectory.appending(path: "Imports/Project Media", directoryHint: .isDirectory)
        #endif
    }

    /// Where the video inside `project` goes when it is taken out.
    static func mediaURL(for project: CaptionProject) -> URL {
        let name = project.video.fileName.isEmpty ? "Video.mp4" : (project.video.fileName as NSString).lastPathComponent
        return mediaDirectory.appending(path: project.id.uuidString, directoryHint: .isDirectory).appending(path: name)
    }

    /// Copies the video at the start of a project file out to `destination`.
    static func extractVideo(from url: URL, length: UInt64, to destination: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = destination.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).extracting")
        fileManager.createFile(atPath: temporary.path, contents: nil)
        do {
            let input = try FileHandle(forReadingFrom: url)
            defer { try? input.close() }
            let output = try FileHandle(forWritingTo: temporary)
            defer { try? output.close() }
            var remaining = length
            while remaining > 0 {
                let chunk = try input.read(upToCount: Int(min(remaining, 4 * 1024 * 1024))) ?? Data()
                guard !chunk.isEmpty else { throw ProjectError.videoUnreadable }
                try output.write(contentsOf: chunk)
                remaining -= UInt64(chunk.count)
            }
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw error
        }
        try? fileManager.removeItem(at: destination)
        try fileManager.moveItem(at: temporary, to: destination)
    }

    /// Finds the video for a project that was just read from `url`, taking it out of the file
    /// if it is inside. Returns nil when the project points to a video that can't be found.
    @concurrent
    static func locateVideo(for contents: Contents, projectAt url: URL) async throws -> URL? {
        let project = contents.project
        let fileManager = FileManager.default
        if let original = project.video.reference?.resolve() {
            if !project.video.embedded { return original }
            // Use the original only when it is still the file that was put in the project.
            let scoped = original.startAccessingSecurityScopedResource()
            defer { if scoped { original.stopAccessingSecurityScopedResource() } }
            let size = (try? fileManager.attributesOfItem(atPath: original.path)[.size] as? NSNumber)?.uint64Value
            if size == contents.videoLength { return original }
        }
        if contents.videoLength > 0 {
            let destination = mediaURL(for: project)
            let size = (try? fileManager.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.uint64Value
            if size != contents.videoLength {
                try extractVideo(from: url, length: contents.videoLength, to: destination)
            }
            return destination
        }
        // A video kept in the same folder as the project, under the name it had.
        let sibling = url.deletingLastPathComponent().appending(path: project.video.fileName)
        if !project.video.fileName.isEmpty, fileManager.isReadableFile(atPath: sibling.path), CaptionQueue.isVideo(sibling) { return sibling }
        return nil
    }

    /// A small JPEG of the frame at `time`, with the captions drawn in when `composition` is given.
    @concurrent
    static func poster(for asset: AVURLAsset, at time: TimeInterval, composition: AVVideoComposition?) async -> Data? {
        func jpeg(with composition: AVVideoComposition?) async -> Data? {
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.videoComposition = composition
            generator.maximumSize = CGSize(width: 480, height: 480)
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
            guard let image = try? await generator.image(at: CMTime(seconds: max(0, time), preferredTimescale: 600)).image else { return nil }
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
            return CGImageDestinationFinalize(destination) ? data as Data : nil
        }
        if composition != nil, let data = await jpeg(with: composition) { return data }
        return await jpeg(with: nil)
    }
}
