import AppKit
import SwiftUI

/// What "Add to Dictionary" starts from: the text the engine wrote.
struct DictionaryRequest: Identifiable {
    let id = UUID()
    let heard: String
}

/// Adds a word to a dictionary from a caption: what was heard, how to write it, and any
/// near-misses elsewhere in this video worth fixing at the same time.
struct AddToDictionarySheet: View {
    let item: CaptionItem
    @Environment(\.dismiss) private var dismiss
    @Bindable private var settings = AppSettings.shared

    @State private var heard: String
    @State private var write = ""
    @State private var dictionaryID: UUID?
    @State private var chosen: Set<String> = []
    @State private var suggestions: [(text: String, count: Int)] = []
    @FocusState private var writeFocused: Bool

    init(item: CaptionItem, heard: String) {
        self.item = item
        _heard = State(initialValue: heard)
    }

    private var dictionary: UserDictionary? { settings.dictionary(dictionaryID) }

    /// The video already has a dictionary: the word goes into that one. Choosing another here
    /// would swap the video's dictionary and drop the spellings it has now.
    private var isFixed: Bool { settings.dictionary(item.dictionaryID) != nil }

    /// The words of this video as its captions read now.
    private var videoWords: [TranscriptWord] {
        item.captions.isEmpty ? item.rawWords : item.captions.flatMap(\.words)
    }

    /// Looked up when what they depend on changes, not on every redraw of the sheet.
    private func refreshSuggestions() {
        suggestions = (dictionary ?? UserDictionary(name: "")).suggestions(forHeard: heard, write: write, in: videoWords)
    }

    private var isUsable: Bool { UserDictionary.isUsable(heard: UserDictionary.stored(heard: heard)) }

    private var canAdd: Bool {
        isUsable && !write.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add to Dictionary")
                .font(.headline)
            Grid(alignment: .leading, verticalSpacing: 10) {
                GridRow {
                    Text("When it hears")
                    TextField("Shavon", text: $heard)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Write")
                    TextField("Siobhan", text: $write)
                        .textFieldStyle(.roundedBorder)
                        .focused($writeFocused)
                }
                GridRow {
                    Text("Dictionary")
                    if isFixed {
                        Text(dictionary?.name ?? "")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Dictionary", selection: $dictionaryID) {
                            ForEach(settings.dictionaries) { Text($0.name).tag(Optional($0.id)) }
                            if settings.dictionaries.isEmpty { Text("My Dictionary (new)").tag(UUID?.none) }
                        }
                        .labelsHidden()
                    }
                }
            }
            if !heard.trimmingCharacters(in: .whitespaces).isEmpty, !isUsable {
                Label("This cannot be matched as written. A heard form needs a whole word; a letter with a symbol would match that letter everywhere.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let existing = dictionary?.entry(hearing: heard), existing.write.lowercased() != write.trimmingCharacters(in: .whitespaces).lowercased() {
                Label("“\(heard)” is already written as “\(existing.write)” in this dictionary. Adding it here changes that.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Similar words in this video")
                        .font(.subheadline.weight(.medium))
                    ForEach(suggestions, id: \.text) { suggestion in
                        Toggle(isOn: Binding(get: { chosen.contains(suggestion.text) },
                                             set: { if $0 { chosen.insert(suggestion.text) } else { chosen.remove(suggestion.text) } })) {
                            Text("\(suggestion.text)  ") + Text(suggestion.count == 1 ? "once" : "\(suggestion.count) times").foregroundStyle(.secondary)
                        }
                    }
                    Text("Tick the ones that should also be written this way.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text(isFixed ? "Every match in this video is replaced now. Other videos that use this dictionary follow, unless you have edited their captions."
                         : "This video starts using the dictionary, and every match in it is replaced now.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") { add() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canAdd)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            dictionaryID = settings.dictionary(item.dictionaryID)?.id ?? settings.dictionary(settings.defaultDictionaryID)?.id ?? settings.dictionaries.first?.id
            writeFocused = true
            refreshSuggestions()
        }
        .onChange(of: heard) { _, _ in refreshSuggestions() }
        .onChange(of: write) { _, _ in refreshSuggestions() }
        .onChange(of: dictionaryID) { _, _ in refreshSuggestions() }
    }

    private func add() {
        var target = dictionary ?? settings.addDictionary(named: "My Dictionary")
        let stillOffered = Set(suggestions.map(\.text))
        target.add(write: write, heard: [heard] + chosen.filter { stillOffered.contains($0) }.sorted())
        settings.update(target)
        // The word was asked for on this video, so it applies here even to edited captions.
        if item.dictionaryID != target.id { item.dictionaryID = target.id } else { item.applyDictionary() }
        CaptionQueue.shared.dictionaryChanged(target.id, except: item)
        dismiss()
    }

    /// The text selected in the caption being edited, if a text box has a selection.
    static func selectedText() -> String? {
        guard let text = NSApp.keyWindow?.firstResponder as? NSTextView else { return nil }
        let range = text.selectedRange()
        guard range.length > 0, let selected = (text.string as NSString?)?.substring(with: range) else { return nil }
        let trimmed = selected.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
