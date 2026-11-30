import SwiftUI

/// Settings › Dictionary: the user's lists of tricky words. The list at the top picks which
/// one is shown below and, with its star, which one new videos start with.
struct DictionarySettings: View {
    @Bindable private var settings = AppSettings.shared
    @State private var selectedID: UUID?
    @State private var deleting: UserDictionary?

    private var selected: UserDictionary? {
        settings.dictionary(selectedID) ?? settings.dictionary(settings.defaultDictionaryID) ?? settings.dictionaries.first
    }

    var body: some View {
        Form {
            Section {
                if settings.dictionaries.isEmpty {
                    Text("No dictionaries yet. Create one to fix names, brands and other words the speech engine gets wrong.")
                        .foregroundStyle(.secondary)
                }
                ForEach(settings.dictionaries) { dictionary in
                    row(for: dictionary)
                }
                HStack {
                    Spacer()
                    Button("New Dictionary…") { newDictionary() }
                }
            } header: {
                Text("Dictionaries")
            } footer: {
                Text("A dictionary fixes words the speech engine gets wrong, like names and brands. The starred one is given to the videos you add; each video can use another, or none, in its inspector.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let dictionary = selected {
                Section {
                    if dictionary.entries.isEmpty {
                        Text("No words yet. Add one here, or right-click a caption and choose Add to Dictionary.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(dictionary.entries) { entry in
                        DictionaryEntryRow(entry: entry) { updated in
                            save(dictionary.id) { $0.entries = $0.entries.map { $0.id == updated.id ? updated : $0 } }
                        } onDelete: {
                            save(dictionary.id) { $0.entries.removeAll { $0.id == entry.id } }
                        }
                    }
                    HStack {
                        Spacer()
                        Button("Add Word") { save(dictionary.id) { $0.entries.append(DictionaryEntry(write: "", heard: [])) } }
                    }
                } header: {
                    Text("Words in “\(dictionary.name)”")
                } footer: {
                    Text("Write the word as it should appear, then what the engine writes instead, separated by commas. Capitals and punctuation around a word do not matter when matching; only whole words are replaced. A word takes effect once both sides are filled in. Videos whose captions you have edited keep them as they are: use Add to Dictionary on a caption, or Rebuild from Transcript, to apply a change there.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete Dictionary", role: .destructive) {
                if let deleting { delete(deleting) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("Its \(deleting?.entries.count ?? 0) words are removed, and videos that use it go back to what the engine heard.")
        }
    }

    // MARK: - Dictionary rows

    private func row(for dictionary: UserDictionary) -> some View {
        let isDefault = settings.dictionary(settings.defaultDictionaryID)?.id == dictionary.id
        let isSelected = selected?.id == dictionary.id
        return HStack(spacing: 10) {
            Button {
                settings.defaultDictionaryID = isDefault ? nil : dictionary.id
            } label: {
                Image(systemName: isDefault ? "star.fill" : "star")
                    .foregroundStyle(isDefault ? Color.yellow : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(isDefault ? "The default for new videos. Click to have no default." : "Make this the default for new videos")
            Text(dictionary.name)
                .fontWeight(isSelected ? .semibold : .regular)
            if isDefault {
                Text("Default")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(Color.accentColor)
            }
            Spacer()
            Text(dictionary.entries.count == 1 ? "1 word" : "\(dictionary.entries.count) words")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Menu {
                Button("Rename…") { rename(dictionary) }
                Button("Delete…", role: .destructive) { deleting = dictionary }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Rename or delete this dictionary")
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { selectedID = dictionary.id }
        .listRowBackground(isSelected ? Color.accentColor.opacity(0.12) : nil)
    }

    // MARK: - Changes

    /// Changes a dictionary, starting from what is stored now rather than from what a row saw
    /// when it was drawn, and runs it again over the unedited videos that use it.
    private func save(_ id: UUID, _ change: (inout UserDictionary) -> Void) {
        guard var updated = settings.dictionary(id) else { return }
        change(&updated)
        settings.update(updated)
        CaptionQueue.shared.dictionaryChanged(id)
    }

    private func newDictionary() {
        guard let name = NamePrompt.run(title: "New Dictionary", message: "Name this dictionary.", defaultValue: "My Dictionary") else { return }
        selectedID = settings.addDictionary(named: name).id
    }

    private func rename(_ dictionary: UserDictionary) {
        guard let name = NamePrompt.run(title: "Rename Dictionary", message: "A new name for “\(dictionary.name)”.", defaultValue: dictionary.name) else { return }
        save(dictionary.id) { $0.name = name }
    }

    private func delete(_ dictionary: UserDictionary) {
        settings.removeDictionary(dictionary.id)
        CaptionQueue.shared.dictionaryRemoved(dictionary.id)
        if selectedID == dictionary.id { selectedID = nil }
    }
}

/// One word: its spelling and the forms it is heard as. Saved when the cursor leaves a field,
/// not on every keystroke, so a half-typed form is never applied to the captions.
private struct DictionaryEntryRow: View {
    let entry: DictionaryEntry
    let onChange: (DictionaryEntry) -> Void
    let onDelete: () -> Void

    @State private var write = ""
    @State private var heard = ""
    @State private var refused: [String] = []
    @FocusState private var focus: Field?

    private enum Field { case write, heard }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField("Write", text: $write, prompt: Text("Siobhan"))
                    .focused($focus, equals: .write)
                    .frame(width: 130)
                Text("when it hears")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                TextField("When it hears", text: $heard, prompt: Text("Shavon, shiv on"))
                    .focused($focus, equals: .heard)
                Button(action: onDelete) {
                    Image(systemName: "minus.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Remove this word")
            }
            .labelsHidden()
            if !refused.isEmpty {
                Text("Not usable: \(refused.joined(separator: ", ")). A heard form needs a whole word; a letter with a symbol would match that letter everywhere.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .onAppear { load() }
        .onChange(of: entry) { _, _ in if focus == nil { load() } }
        .onChange(of: focus) { _, _ in commit() }
        .onSubmit { commit() }
    }

    private func load() {
        write = entry.write
        heard = entry.heard.joined(separator: ", ")
    }

    private func commit() {
        var updated = entry
        updated.write = write.trimmingCharacters(in: .whitespacesAndNewlines)
        let forms = heard.split(separator: ",").map { UserDictionary.stored(heard: String($0)) }.filter { !$0.isEmpty }
        refused = forms.filter { !UserDictionary.isUsable(heard: $0) }
        updated.heard = forms.filter { UserDictionary.isUsable(heard: $0) }
        if updated != entry { onChange(updated) }
    }
}
