import SwiftUI

/// The captions as an editable list. Click a time to jump there; edit the text in place.
struct CaptionListView: View {
    @Bindable var item: CaptionItem
    @Environment(AppState.self) private var appState
    @State private var followPlayback = true
    @State private var timingCaption: Caption?
    #if os(macOS)
    @State private var dictionaryRequest: DictionaryRequest?
    #endif

    private var player: PlayerController { appState.player }

    private var currentIndex: Int? {
        item.captions.index(at: player.currentTime)
    }

    /// A caption or a position divider, with an identity that survives edits around it.
    private struct Entry: Identifiable {
        let id: UUID
        let row: PositionListRow
    }

    private var entries: [Entry] {
        item.positionBreaks.listRows(for: item.captions).map { row in
            switch row {
            case .caption(let index, _): Entry(id: item.captions[index].id, row: row)
            case .divider(let position, _): Entry(id: position.id, row: row)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Captions")
                    .font(.headline)
                Spacer()
                Text("\(item.captions.count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                #if os(iOS)
                // The timeline's switch lives here on iPhone and iPad: the bar at the bottom has
                // room for five things, and Export has to be one of them.
                Toggle(isOn: Binding(get: { AppSettings.shared.showTimeline }, set: { AppSettings.shared.showTimeline = $0 })) {
                    Image(systemName: "timeline.selection")
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .accessibilityLabel("Timeline")
                #endif
                Toggle(isOn: $followPlayback) {
                    Image(systemName: "text.line.first.and.arrowtriangle.forward")
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .help("Follow playback")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            if item.captions.isEmpty {
                ContentUnavailableView {
                    Label(item.isTranscribing ? "Listening…" : "No Captions Yet", systemImage: "text.bubble")
                } description: {
                    Text(item.isTranscribing ? "Captions appear here as the speech is recognized." : "Captions are generated from the video's audio, or import a subtitle file in the inspector.")
                }
                // Fills the list's space, so the layout is the same with and without captions.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Looked up once for the whole list: the rows redraw with the player's clock.
                let spellings = item.dictionarySpellings
                ScrollViewReader { proxy in
                    List {
                        ForEach(entries) { entry in
                            switch entry.row {
                            case .caption(let index, let section):
                                let caption = item.captions[index]
                                CaptionRow(caption: caption, isCurrent: index == currentIndex, isSelected: appState.selectedCaptionID == caption.id, item: item,
                                           sectionColor: item.positionBreaks.isEmpty ? nil : PositionSectionColor.color(forSection: section),
                                           onSeek: { appState.selectedCaptionID = caption.id; player.seek(to: caption.start) },
                                           onEditTiming: { timingCaption = caption },
                                           onAddToDictionary: addToDictionary,
                                           markedWords: caption.words.filter { UserDictionary.isSpelling($0.text, in: spellings) })
                                    #if os(macOS)
                                    .modifier(PositionBreakDropTarget(item: item, caption: caption))
                                    #endif
                                    .id(caption.id)
                                    .listRowSeparator(.hidden)
                                    .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
                            case .divider(let position, let section):
                                PositionDividerRow(number: section + 1, color: PositionSectionColor.color(forSection: section))
                                    #if os(macOS)
                                    .draggable(PositionBreakDrag(id: position.id)) {
                                        PositionDividerRow(number: section + 1, color: PositionSectionColor.color(forSection: section))
                                            .frame(width: 220)
                                    }
                                    .help("Drag onto a caption to start this position there")
                                    #endif
                                    .contextMenu {
                                        let up = item.captionForMovingPositionBreak(position.id, by: -1)
                                        let down = item.captionForMovingPositionBreak(position.id, by: 1)
                                        Button("Move Break Up") { if let up { item.movePositionBreak(position.id, toCaption: up) } }
                                            .disabled(up == nil)
                                        Button("Move Break Down") { if let down { item.movePositionBreak(position.id, toCaption: down) } }
                                            .disabled(down == nil)
                                        Divider()
                                        Button("Remove Position Break") { item.removePositionBreak(position.id) }
                                    }
                                    .id(position.id)
                                    .listRowSeparator(.hidden)
                                    .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
                            }
                        }
                    }
                    .listStyle(.plain)
                    #if os(iOS)
                    .scrollDismissesKeyboard(.interactively)
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button("Done") { endEditing() }
                                .fontWeight(.semibold)
                        }
                    }
                    #endif
                    .onChange(of: currentIndex) { _, index in
                        guard followPlayback, player.isPlaying, let index, item.captions.indices.contains(index) else { return }
                        withAnimation { proxy.scrollTo(item.captions[index].id, anchor: .center) }
                    }
                    .onChange(of: appState.selectedCaptionID) { _, id in
                        guard let id, item.captions.contains(where: { $0.id == id }) else { return }
                        withAnimation { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            }
            if item.hasEdits {
                Divider()
                HStack {
                    Text("Edited")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Rebuild from Transcript") { item.rebuildCaptions() }
                        .controlSize(.small)
                        .help("Regroup the captions from the original recognition, discarding edits")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
        }
        .sheet(item: $timingCaption) { caption in
            TimingEditorView(caption: caption, playhead: player.currentTime) { start, end in
                item.retime(caption.id, start: start, end: end)
            }
        }
        #if os(macOS)
        .sheet(item: $dictionaryRequest) { request in
            AddToDictionarySheet(item: item, heard: request.heard)
        }
        #endif
    }

    private func addToDictionary(_ heard: String) {
        #if os(macOS)
        dictionaryRequest = DictionaryRequest(heard: heard)
        #endif
    }
}

/// Start and end of one caption, typed or taken from the playhead.
struct TimingEditorView: View {
    let caption: Caption
    let playhead: TimeInterval
    let onSave: (TimeInterval, TimeInterval) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var startText = ""
    @State private var endText = ""

    private var start: TimeInterval? { TimeFormat.parse(startText) }
    private var end: TimeInterval? { TimeFormat.parse(endText) }
    private var isValid: Bool {
        guard let start, let end else { return false }
        return end > start
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(caption.isBlank ? "Blank line timing" : "Timing for “\(caption.text)”")
                .font(.headline)
                .lineLimit(2)
            Grid(alignment: .leading, verticalSpacing: 10) {
                GridRow {
                    Text("Start")
                    TextField("0:00.000", text: $startText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 130)
                        .monospacedDigit()
                        .timeKeyboard()
                    Button("Playhead") { startText = TimeFormat.precise(playhead) }
                }
                GridRow {
                    Text("End")
                    TextField("0:00.000", text: $endText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 130)
                        .monospacedDigit()
                        .timeKeyboard()
                    Button("Playhead") { endText = TimeFormat.precise(playhead) }
                }
            }
            Text("Minutes, seconds and a fraction, like 0:18.4. The caption's words are spread over the new span.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let start, let end { onSave(start, end) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!isValid)
            }
        }
        .padding(20)
        .frame(minWidth: 360)
        .onAppear {
            startText = TimeFormat.precise(caption.start)
            endText = TimeFormat.precise(caption.end)
        }
        #if !os(macOS)
        .presentationDetents([.medium])
        #endif
    }
}

struct CaptionRow: View {
    let caption: Caption
    let isCurrent: Bool
    var isSelected = false
    let item: CaptionItem
    /// The color of the caption's position section; nil while the video has a single position.
    var sectionColor: Color? = nil
    let onSeek: () -> Void
    let onEditTiming: () -> Void
    var onAddToDictionary: (String) -> Void = { _ in }
    /// The words of this caption that are written the dictionary's way.
    var markedWords: [TranscriptWord] = []

    @State private var text: String = ""
    @FocusState private var focused: Bool
    @State private var showDictionaryWords = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: onSeek) {
                Text(TimeFormat.cue(caption.start))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .frame(width: 56, alignment: .leading)
            .padding(.top, 3)
            if item.speakerMode.isOn {
                SpeakerChip(caption: caption, style: item.style) { item.setSpeaker($0, of: caption.id) }
                    .padding(.top, 1)
            }
            TextField("Blank line, nothing shown", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit { commit() }
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
                // The caption changed underneath the field (split, merge, translation): show the new
                // text even while it has focus, or the old text would be saved back when focus leaves.
                .onChange(of: caption.text) { _, new in text = new }
                #if os(iOS)
                // Captions are single lines: Return commits and puts the keyboard away instead of adding a line.
                .submitLabel(.done)
                .onChange(of: text) { _, new in
                    if new.contains("\n") {
                        text = new.replacingOccurrences(of: "\n", with: "")
                        focused = false
                    }
                }
                #endif
                .font(.body)
            if !markedWords.isEmpty {
                dictionaryMark
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(isCurrent ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1.5)
            }
        }
        .overlay(alignment: .leading) {
            if let sectionColor {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(sectionColor)
                    .frame(width: 3)
                    .padding(.vertical, 3)
            }
        }
        .onAppear { text = caption.text }
        .contextMenu {
            // Each of these saves what is typed in the field first, so choosing one mid-edit keeps the typing.
            if splitWords.count > 1 {
                Menu("Split Before") {
                    ForEach(Array(splitWords.enumerated().dropFirst()), id: \.offset) { index, word in
                        Button(word) { commit(); item.split(caption.id, atWord: index) }
                    }
                }
            }
            Button("Merge with Next") { commit(); item.mergeWithNext(caption.id) }
                .disabled(item.captions.last?.id == caption.id)
            Button("Insert Blank Line After") { commit(); item.insertBlank(after: caption.id) }
            Button("Start New Position Here") { commit(); item.startPosition(at: caption.id) }
                .disabled(!item.canStartPosition(at: caption.id))
            Button("Edit Timing…") { commit(); onEditTiming() }
            #if os(macOS)
            if !caption.isBlank {
                Menu("Add to Dictionary") {
                    ForEach(dictionaryWords, id: \.self) { word in
                        Button(word) { onAddToDictionary(word) }
                    }
                    Divider()
                    // The selection is read when the item is chosen: the menu is built before it exists.
                    Button("Selected Text or Whole Caption…") { onAddToDictionary(AddToDictionarySheet.selectedText() ?? caption.text) }
                }
            }
            #endif
            if item.speakerMode.isOn {
                Menu("Speaker") {
                    Button("No speaker") { item.setSpeaker(nil, of: caption.id) }
                    ForEach(1...CaptionStyle.maxSpeakers, id: \.self) { number in
                        Button("Speaker \(number)") { item.setSpeaker(number, of: caption.id) }
                    }
                }
            }
            Divider()
            Button("Delete", role: .destructive) { item.delete(caption.id) }
        }
    }

    private func commit() {
        item.updateText(of: caption.id, to: text)
    }

    /// The words Split Before offers: the ones typed in the field while it differs from the caption,
    /// which is how the caption reads once the typing is saved.
    private var splitWords: [String] {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typed != caption.text else { return caption.words.map(\.text) }
        return typed.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).map(String.init)
    }

    /// A mark on a caption that holds a word from the dictionary, so a replacement made by
    /// mistake is easy to spot. Clicking it shows the word and what the engine had heard.
    private var dictionaryMark: some View {
        Button {
            showDictionaryWords = true
        } label: {
            Image(systemName: "character.book.closed.fill")
                .font(.caption)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.purple)
        .padding(.top, 4)
        .help("From your dictionary: \(markedWords.map(\.text).joined(separator: ", ")). Click to see what was heard.")
        .popover(isPresented: $showDictionaryWords, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 8) {
                Text("From your dictionary")
                    .font(.headline)
                ForEach(Array(markedWords.enumerated()), id: \.offset) { _, word in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(word.text)
                            .fontWeight(.semibold)
                        if let heard = item.heard(for: word) {
                            Text("heard “\(heard)”")
                                .foregroundStyle(.secondary)
                        } else {
                            Text("as heard")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Not what was said? Type over it in the caption, or take it out of the dictionary.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(width: 280, alignment: .leading)
        }
    }

    /// The caption's words without the punctuation around them, each once.
    private var dictionaryWords: [String] {
        var seen: Set<String> = []
        return caption.words.map { $0.text.trimmingCharacters(in: .punctuationCharacters.union(.symbols)) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}

#if os(iOS)
/// Resigns whatever text field has the keyboard.
@MainActor func endEditing() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
#endif

private extension View {
    /// Digits and punctuation for a time like 0:18.4 on iOS; no change on the Mac.
    @ViewBuilder func timeKeyboard() -> some View {
        #if os(iOS)
        self.keyboardType(.numbersAndPunctuation)
        #else
        self
        #endif
    }
}
