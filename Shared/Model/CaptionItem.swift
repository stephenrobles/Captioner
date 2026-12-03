import AVFoundation
import Foundation
import Observation
import os

/// One video in the queue: its media, its captions, and how they look.
@Observable
final class CaptionItem: Identifiable {
    enum Status: Equatable {
        case loading
        case waiting
        case transcribing
        case ready
        case exporting
        case exported
        case failed(String)

        var isBusy: Bool {
            switch self {
            case .loading, .transcribing, .exporting: true
            default: false
            }
        }
    }

    enum Source: Equatable {
        case video
        case subtitles(URL)

        var title: String {
            switch self {
            case .video: "Video"
            case .subtitles(let url): url.lastPathComponent
            }
        }
    }

    let id = UUID()
    let url: URL
    let asset: AVURLAsset
    let overlay: CaptionOverlay

    private(set) var info: CaptionComposition.VideoInfo?
    private(set) var composition: AVVideoComposition?
    private(set) var job: TranscriptionJob?
    private(set) var rawWords: [TranscriptWord] = []

    var status: Status = .loading
    var source: Source = .video
    var localeIdentifier: String
    var captions: [Caption] = [] {
        didSet { publish() }
    }
    var style: CaptionStyle {
        didSet {
            if oldValue.grouping != style.grouping, !hasEdits, !rawWords.isEmpty {
                forgetEdits()
                captions = CaptionBuilder.captions(from: corrected(rawWords), grouping: style.grouping)
            }
            publish()
        }
    }
    var placement: PlacementSettings {
        didSet { publish() }
    }
    /// Where the caption position changes, in time order. `placement` covers the video up to the first one.
    var positionBreaks: [PositionBreak] = [] {
        didSet { publish() }
    }
    var textOptions: TextOptions {
        didSet { publish() }
    }
    /// The user dictionary whose spellings replace what the engine heard; nil for none.
    var dictionaryID: UUID? {
        didSet { if oldValue != dictionaryID { applyDictionary(replacing: oldValue) } }
    }
    var watermark: WatermarkSettings {
        didSet { publish() }
    }
    /// Whether, and how many, speakers to look for. Turning it on identifies them; off clears them.
    var speakerMode: SpeakerMode {
        didSet { if oldValue != speakerMode { speakerModeChanged() } }
    }
    private(set) var isDetectingSpeakers = false
    /// What detection is doing right now ("Listening for voices…").
    private(set) var speakerStatus = ""
    private(set) var speakerProgress: Double = 0
    /// How many voices the last detection found.
    private(set) var speakerCount = 0
    var speakerError: String?
    @ObservationIgnored private var speakerTask: Task<Void, Never>?
    /// Set once the captions have been edited, so a style change stops regrouping them.
    var hasEdits = false
    /// Arrived through a watched folder: handled without the Finder popping up.
    var isFromWatchedFolder = false
    /// Present while the captions are a translation of the original speech.
    var translation: TranslationInfo?
    var isTranslating = false
    var translationError: String?
    var exportProgress: Double = 0
    var exportedURL: URL?
    /// Whether `exportedURL` is a captions-only movie (transparent, no audio) rather than the captioned video.
    var exportedCaptionsOnly = false

    /// The window's undo manager while this video is in the editor; edits register with it.
    @ObservationIgnored weak var undoManager: UndoManager?
    /// Called just before an undo or redo changes this video.
    @ObservationIgnored var willRestore: (() -> Void)?
    @ObservationIgnored private var lastPlacementEdit: (section: Int, at: Date)?
    @ObservationIgnored private var isRestoring = false

    /// Called whenever the rendered captions change; the preview uses it to repaint a paused frame.
    @ObservationIgnored var onRenderChange: (() -> Void)?

    var name: String { url.deletingPathExtension().lastPathComponent }
    var renderSize: CGSize { info?.renderSize ?? CGSize(width: 16, height: 9) }
    var duration: TimeInterval { info?.duration.seconds ?? 0 }
    var orientation: FrameOrientation { FrameOrientation.of(renderSize) }
    var hasCaptions: Bool { !captions.isEmpty }
    var isTranscribing: Bool { job?.isRunning ?? false }
    var locale: Locale { Locale(identifier: localeIdentifier) }

    init(url: URL, settings: AppSettings) {
        self.url = url
        asset = AVURLAsset(url: url)
        localeIdentifier = settings.localeIdentifier
        style = settings.defaultStyle
        placement = settings.placement
        textOptions = settings.textOptions
        dictionaryID = settings.dictionary(settings.defaultDictionaryID)?.id
        watermark = settings.watermark
        speakerMode = settings.speakerMode
        overlay = CaptionOverlay(snapshot: RenderSnapshot(captions: [], style: settings.defaultStyle, placement: settings.placement,
                                                          textOptions: settings.textOptions, hold: settings.captionHold, watermark: settings.watermark))
    }

    var snapshot: RenderSnapshot {
        RenderSnapshot(captions: captions, style: style, placement: placement, textOptions: textOptions, hold: AppSettings.shared.captionHold,
                       watermark: watermark, positionBreaks: positionBreaks)
    }

    private func publish() {
        overlay.snapshot = snapshot
        onRenderChange?()
    }

    func refreshRender() {
        publish()
    }

    /// Reads the video's size, orientation and duration and sets up its composition.
    func load() async {
        let started = Date()
        do {
            let info = try await CaptionComposition.inspect(asset)
            self.info = info
            composition = CaptionComposition.make(info: info, overlay: overlay)
            status = .waiting
            Self.log.notice("Loaded \(self.name, privacy: .public): \(Int(info.renderSize.width))×\(Int(info.renderSize.height)) in \(Date().timeIntervalSince(started), format: .fixed(precision: 2))s")
        } catch {
            status = .failed(error.localizedDescription)
            Self.log.error("Failed to load \(self.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    static let log = Logger(subsystem: "fm.beard.Captioner", category: "queue")

    /// A fresh composition over the live overlay; the preview uses one to repaint a paused frame.
    func makeComposition() -> AVVideoComposition? {
        guard let info else { return nil }
        return CaptionComposition.make(info: info, overlay: overlay)
    }

    /// A composition for export, frozen to the captions as they are now. `captionsOnly` draws
    /// them over a transparent frame instead of the video.
    func exportComposition(captionsOnly: Bool = false) -> AVVideoComposition? {
        guard let info else { return nil }
        return CaptionComposition.make(info: info, overlay: CaptionOverlay(snapshot: snapshot), captionsOnly: captionsOnly)
    }

    // MARK: - Undo

    /// What an undo puts back: the captions, the position breaks and where the captions sit.
    private struct EditState: Equatable {
        var captions: [Caption]
        var hasEdits: Bool
        var positionBreaks: [PositionBreak]
        var placement: PlacementSettings
        var dictionaryID: UUID?
    }

    private var editState: EditState {
        EditState(captions: captions, hasEdits: hasEdits, positionBreaks: positionBreaks, placement: placement, dictionaryID: dictionaryID)
    }

    /// Runs an edit and, when it changed something, registers how to take it back. Returns
    /// whether it did.
    @discardableResult private func undoable(_ name: String, from earlier: EditState? = nil, _ change: () -> Void) -> Bool {
        // Any other edit ends a run of position changes: the next one is a step of its own.
        lastPlacementEdit = nil
        let before = earlier ?? editState
        change()
        guard let undoManager, editState != before else { return false }
        undoManager.registerUndo(withTarget: self) { $0.restore(before, name: name) }
        undoManager.setActionName(name)
        return true
    }

    /// Puts `state` back. Registering the current state on the way makes the undo redoable.
    private func restore(_ state: EditState, name: String) {
        // Finish a caption edit in progress and bring this video to the front, so an undo is
        // never applied to text being typed or to a video that is not showing.
        willRestore?()
        let current = editState
        undoManager?.registerUndo(withTarget: self) { $0.restore(current, name: name) }
        undoManager?.setActionName(name)
        lastPlacementEdit = nil
        // The captions come back as they were; the dictionary must not run over them again.
        isRestoring = true
        dictionaryID = state.dictionaryID
        isRestoring = false
        captions = state.captions
        hasEdits = state.hasEdits
        positionBreaks = state.positionBreaks
        placement = state.placement
    }

    /// Drops the undo history: the captions were replaced wholesale (generated, imported,
    /// translated, regrouped), so the steps that led here no longer apply.
    func forgetEdits() {
        undoManager?.removeAllActions(withTarget: self)
        lastPlacementEdit = nil
    }

    // MARK: - Position sections

    /// The section whose position applies at `time`: the one the caption on screen started in.
    func sectionIndex(at time: TimeInterval) -> Int {
        positionBreaks.sectionIndex(at: snapshot.positionTime(at: time))
    }

    /// Section 0 is the video's own placement; the rest belong to the breaks.
    func placement(inSection index: Int) -> PlacementSettings {
        positionBreaks.indices.contains(index - 1) ? positionBreaks[index - 1].placement : placement
    }

    func setPlacement(_ newValue: PlacementSettings, inSection index: Int) {
        let apply = { [self] in
            if index == 0 {
                placement = newValue
            } else if positionBreaks.indices.contains(index - 1) {
                positionBreaks[index - 1].placement = newValue
            }
        }
        // A drag sends a stream of changes; the first one that moves anything remembers where
        // the captions were, and the rest of the drag belongs to that step.
        let now = Date()
        if let last = lastPlacementEdit, last.section == index, now.timeIntervalSince(last.at) < 1 {
            apply()
            lastPlacementEdit = (index, now)
        } else if undoable("Move Captions", apply) {
            lastPlacementEdit = (index, now)
        }
    }

    /// Whether a new position can begin at this caption: not at the first one, which already
    /// opens the video, and not where a break already sits.
    func canStartPosition(at captionID: UUID) -> Bool {
        guard let index = captions.firstIndex(where: { $0.id == captionID }), index > 0 else { return false }
        let start = captions[index].start
        return !positionBreaks.contains { $0.time == start }
    }

    /// Starts a new position at this caption, in the same place as the section it leaves.
    func startPosition(at captionID: UUID) {
        undoable("Start New Position") {
            guard canStartPosition(at: captionID), let caption = captions.first(where: { $0.id == captionID }) else { return }
            let section = positionBreaks.sectionIndex(at: caption.start)
            let position = PositionBreak(time: caption.start, placement: placement(inSection: section))
            positionBreaks.insert(position, at: section)
        }
    }

    /// Whether break `id` can begin at this caption instead. Never at the first caption, which
    /// opens the video, and never past a neighboring break.
    func canMovePositionBreak(_ id: UUID, toCaption captionID: UUID) -> Bool {
        guard let index = captions.firstIndex(where: { $0.id == captionID }), index > 0 else { return false }
        return positionBreaks.canMove(id, to: captions[index].start)
    }

    /// Moves a break so its position begins at this caption.
    @discardableResult func movePositionBreak(_ id: UUID, toCaption captionID: UUID) -> Bool {
        guard canMovePositionBreak(id, toCaption: captionID), let caption = captions.first(where: { $0.id == captionID }) else { return false }
        var moved = false
        undoable("Move Position Break") { moved = positionBreaks.move(id, to: caption.start) }
        return moved
    }

    /// The caption a break would begin at after moving `offset` rows up (-1) or down (1) in
    /// the list; nil when it cannot move that way.
    func captionForMovingPositionBreak(_ id: UUID, by offset: Int) -> UUID? {
        guard let index = positionBreaks.firstIndex(where: { $0.id == id }) else { return nil }
        let current = positionBreaks.captionIndex(after: index, in: captions)
        if current == nil, offset > 0 { return nil }
        let target = (current ?? captions.count) + offset
        guard captions.indices.contains(target), canMovePositionBreak(id, toCaption: captions[target].id) else { return nil }
        return captions[target].id
    }

    /// Removes a break; its captions fall back to the position before it.
    func removePositionBreak(_ id: UUID) {
        undoable("Remove Position Break") {
            positionBreaks.removeAll { $0.id == id }
        }
    }

    // MARK: - Dictionary

    private var dictionary: UserDictionary? { AppSettings.shared.dictionary(dictionaryID) }

    /// The spellings of this video's dictionary, to mark them in the caption list.
    var dictionarySpellings: Set<String> {
        translation == nil ? dictionary?.spellingKeys ?? [] : []
    }

    /// What the engine heard where `word` now stands, when it was something else: "Shavon"
    /// for a "Siobhan" the dictionary wrote. Nil when the word is as it was heard, or when the
    /// caption has been retimed away from the speech.
    func heard(for word: TranscriptWord) -> String? {
        let original = rawWords.filter { $0.start >= word.start - 0.02 && $0.start < word.end - 0.001 }.map(\.text).joined(separator: " ")
        return original.isEmpty || original == word.text ? nil : original
    }

    /// The recognized words with the dictionary's spellings in place, ready to be grouped.
    private func corrected(_ words: [TranscriptWord]) -> [TranscriptWord] {
        dictionary?.applying(to: words) ?? words
    }

    /// Runs the dictionary over the captions after it, or the choice of it, changed. Unedited
    /// captions are grouped again from what the engine heard, so switching back to None or to
    /// another dictionary is clean. Edited ones keep their edits and take the new spellings in
    /// place, which cannot be taken back by changing the dictionary again (it can be undone):
    /// pass `includingEdited: false` when the change was not asked for on this video. A
    /// translation is left alone; the dictionary is for the language that was spoken.
    /// `replacing` is the dictionary the video had before, when the choice itself changed, so
    /// that an undo puts the choice back along with the captions.
    func applyDictionary(includingEdited: Bool = true, replacing previous: UUID?? = nil) {
        guard !isRestoring else { return }
        var before = editState
        if let previous { before.dictionaryID = previous }
        undoable("Apply Dictionary", from: before) {
            guard !captions.isEmpty, translation == nil else { return }
            if !hasEdits, !rawWords.isEmpty {
                let rebuilt = CaptionBuilder.captions(from: corrected(rawWords), grouping: style.grouping)
                // Same words: keep the captions, and with them the selection and the scroll position.
                if rebuilt.map(\.words) != captions.map(\.words) { captions = rebuilt }
            } else if includingEdited, let matcher = dictionary?.matcher() {
                captions = captions.map { caption in
                    Caption(id: caption.id, words: matcher.applying(to: caption.words), speaker: caption.speaker)
                }
            }
        }
    }

    // MARK: - Generating captions

    func startTranscription(completion: @escaping @MainActor () -> Void) {
        job?.cancel()
        let job = TranscriptionJob(locale: locale, maskProfanity: !textOptions.showCurseWords, vocabulary: dictionary?.vocabulary ?? [])
        self.job = job
        status = .transcribing
        let started = Date()
        job.start(url: url) { [weak self] words in
            guard let self else { return }
            Self.log.notice("Transcribed \(self.name, privacy: .public): \(words.count) words in \(Date().timeIntervalSince(started), format: .fixed(precision: 1))s")
            forgetEdits()
            rawWords = words
            hasEdits = false
            translation = nil
            translationError = nil
            captions = CaptionBuilder.captions(from: corrected(words), grouping: style.grouping)
            status = .ready
            speakerCount = 0
            if speakerMode.isOn { detectSpeakers() }
            completion()
        }
        Task { [weak self, weak job] in
            // Surface failures and cancellations as the item's status.
            while let job, job.isRunning { try? await Task.sleep(for: .milliseconds(250)) }
            guard let self, let job, self.job === job else { return }
            switch job.phase {
            case .failed(let message):
                status = .failed(message)
                completion()
            case .cancelled:
                if status == .transcribing { status = hasCaptions ? .ready : .waiting }
                completion()
            default:
                break
            }
        }
    }

    func cancelTranscription() {
        job?.cancel()
        job = nil
        if status == .transcribing { status = hasCaptions ? .ready : .waiting }
    }

    // MARK: - Speakers

    /// Listens to the video again and labels every word with a voice, then colors the captions.
    /// Unedited captions are regrouped so a line never spans two speakers; edited ones keep
    /// their grouping and take the voice that covers most of each line.
    func detectSpeakers() {
        speakerTask?.cancel()
        guard speakerMode.isOn, !rawWords.isEmpty else { return }
        let mode = speakerMode
        let words = rawWords
        let url = self.url
        isDetectingSpeakers = true
        speakerProgress = 0
        speakerStatus = SpeakerDetector.needsModelDownload ? "Downloading the speaker model…" : "Reading audio…"
        speakerError = nil
        let started = Date()
        speakerTask = Task { [weak self] in
            let outcome: Result<[Int?], Error>
            do {
                outcome = .success(try await SpeakerDetector.detect(url: url, words: words, mode: mode) { phase in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        switch phase {
                        case .downloading(let fraction):
                            speakerStatus = "Downloading the speaker model…"
                            speakerProgress = fraction
                        case .preparing:
                            speakerStatus = "Preparing the speaker model…"
                            speakerProgress = 0
                        case .listening(let fraction):
                            speakerStatus = "Listening for voices…"
                            speakerProgress = fraction
                        }
                    }
                })
            } catch {
                outcome = .failure(error)
            }
            guard let self, !Task.isCancelled else { return }
            isDetectingSpeakers = false
            switch outcome {
            case .success(let labels):
                guard rawWords == words else { return }
                var labelled = words
                for index in labelled.indices { labelled[index].speaker = labels[index] }
                applySpeakers(words: labelled)
                Self.log.notice("Identified \(self.speakerCount) speakers in \(self.name, privacy: .public) in \(Date().timeIntervalSince(started), format: .fixed(precision: 1))s")
            case .failure(let error):
                speakerError = error.localizedDescription
                Self.log.error("Speaker detection failed for \(self.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func applySpeakers(words labelled: [TranscriptWord]) {
        forgetEdits()
        rawWords = labelled
        if var translation {
            // The originals are kept for "Original": give them the same voices by time.
            translation.originalWords = translation.originalWords.map { word in
                var updated = word
                updated.speaker = CaptionBuilder.dominantSpeaker(of: labelled.filter { $0.end > word.start && $0.start < word.end })
                return updated
            }
            translation.originalCaptions = translation.originalCaptions.map { caption in
                var updated = caption
                updated.speaker = Self.speaker(covering: caption, in: labelled)
                return updated
            }
            self.translation = translation
        }
        speakerCount = Set(labelled.compactMap(\.speaker)).count
        if hasEdits {
            captions = captions.map { caption in
                var updated = caption
                updated.speaker = Self.speaker(covering: caption, in: labelled)
                updated.words = updated.words.map { var word = $0; word.speaker = updated.speaker; return word }
                return updated
            }
        } else {
            captions = CaptionBuilder.captions(from: corrected(labelled), grouping: style.grouping)
        }
    }

    /// The voice that speaks for most of `caption`'s span.
    private static func speaker(covering caption: Caption, in words: [TranscriptWord]) -> Int? {
        let overlapping = words.filter { $0.end > caption.start && $0.start < caption.end }
        return CaptionBuilder.dominantSpeaker(of: overlapping)
    }

    private func speakerModeChanged() {
        speakerTask?.cancel()
        isDetectingSpeakers = false
        speakerError = nil
        if speakerMode.isOn {
            detectSpeakers()
        } else {
            forgetEdits()
            speakerCount = 0
            rawWords = rawWords.map { var word = $0; word.speaker = nil; return word }
            captions = captions.map { caption in
                var cleared = caption
                cleared.speaker = nil
                cleared.words = cleared.words.map { var word = $0; word.speaker = nil; return word }
                return cleared
            }
        }
    }

    /// Changes one caption's voice by hand.
    func setSpeaker(_ speaker: Int?, of captionID: UUID) {
        undoable("Change Speaker") {
            guard let index = captions.firstIndex(where: { $0.id == captionID }), captions[index].speaker != speaker else { return }
            captions[index].speaker = speaker
            captions[index].words = captions[index].words.map { var word = $0; word.speaker = speaker; return word }
            hasEdits = true
        }
    }

    func importSubtitles(from subtitleURL: URL) throws {
        let words = try SubtitleImporter.words(from: subtitleURL)
        cancelTranscription()
        forgetEdits()
        source = .subtitles(subtitleURL)
        rawWords = words
        hasEdits = false
        translation = nil
        translationError = nil
        captions = CaptionBuilder.captions(from: corrected(words), grouping: style.grouping)
        status = .ready
        speakerCount = 0
        if speakerMode.isOn { detectSpeakers() }
    }

    func rebuildCaptions() {
        undoable("Rebuild Captions") {
            guard !rawWords.isEmpty else { return }
            captions = CaptionBuilder.captions(from: corrected(rawWords), grouping: style.grouping)
            hasEdits = false
        }
    }

    // MARK: - Translation

    /// The captions a translation starts from: always the original speech, never a translation.
    var captionsForTranslation: [Caption] {
        translation?.originalCaptions ?? captions
    }

    /// Replaces the captions with translated words, keeping the originals to come back to.
    func applyTranslation(words: [TranscriptWord], targetIdentifier: String) {
        forgetEdits()
        if translation == nil {
            translation = TranslationInfo(targetIdentifier: targetIdentifier, originalWords: rawWords, originalCaptions: captions, hadEdits: hasEdits)
        } else {
            translation?.targetIdentifier = targetIdentifier
        }
        rawWords = words
        captions = CaptionBuilder.captions(from: words, grouping: style.grouping)
        hasEdits = false
        translationError = nil
    }

    func revertTranslation() {
        guard let translation else { return }
        forgetEdits()
        rawWords = translation.originalWords
        captions = translation.originalCaptions
        self.translation = nil
        translationError = nil
        hasEdits = translation.hadEdits
        // The dictionary may have changed, or been chosen, while the translation was showing.
        applyDictionary()
    }

    // MARK: - Editing

    func updateText(of captionID: UUID, to text: String) {
        undoable("Edit Caption") {
            guard let index = captions.firstIndex(where: { $0.id == captionID }) else { return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed != captions[index].text else { return }
            // An emptied line becomes a blank caption: nothing shows while it is on screen.
            captions[index] = captions[index].replacingText(trimmed)
            hasEdits = true
        }
    }

    /// Adds a blank caption after `captionID`, filling the gap up to the next caption (or one
    /// second when it is the last).
    func insertBlank(after captionID: UUID) {
        undoable("Insert Blank Line") {
            guard let index = captions.firstIndex(where: { $0.id == captionID }) else { return }
            let start = captions[index].end
            let end = index + 1 < captions.count ? max(captions[index + 1].start, start + 0.05) : start + 1
            captions.insert(.blank(start: start, end: end), at: index + 1)
            hasEdits = true
        }
    }

    func split(_ captionID: UUID, atWord wordIndex: Int) {
        undoable("Split Caption") {
            guard let index = captions.firstIndex(where: { $0.id == captionID }) else { return }
            captions = CaptionBuilder.split(captions, at: index, wordIndex: wordIndex)
            hasEdits = true
        }
    }

    func mergeWithNext(_ captionID: UUID) {
        undoable("Merge Captions") {
            guard let index = captions.firstIndex(where: { $0.id == captionID }) else { return }
            captions = CaptionBuilder.mergeWithNext(captions, at: index)
            hasEdits = true
        }
    }

    func delete(_ captionID: UUID) {
        undoable("Delete Caption") {
            captions.removeAll { $0.id == captionID }
            hasEdits = true
        }
    }

    func retime(_ captionID: UUID, start: TimeInterval, end: TimeInterval) {
        undoable("Change Timing") {
            guard let index = captions.firstIndex(where: { $0.id == captionID }) else { return }
            let oldStart = captions[index].start
            // An end that was moved is an end that was chosen: the caption stops holding past it.
            let endMoved = abs(end - captions[index].end) > 0.001
            captions[index] = captions[index].retimed(start: start, end: end)
            if endMoved { captions[index].endsOnTime = true }
            captions = CaptionBuilder.normalized(captions)
            // A position that begins at this caption moves with it.
            if !positionBreaks.isEmpty, let moved = captions.first(where: { $0.id == captionID }) {
                positionBreaks.captionMoved(from: oldStart, to: moved.start)
            }
            hasEdits = true
        }
    }
}
