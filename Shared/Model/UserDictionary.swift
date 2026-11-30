import Foundation

/// One spelling to write, and the ways the speech engine tends to hear it.
nonisolated struct DictionaryEntry: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    /// The word as it should appear, capitals included: "Siobhan", "iPhone".
    var write: String
    /// What the engine produces instead: "Shavon", "shiv on".
    var heard: [String]
}

/// A user's list of tricky words. Apple's speech engine takes no vocabulary hints that it acts
/// on, so the list is applied after recognition: wherever the engine wrote one of an entry's
/// heard forms, the entry's spelling goes in its place.
nonisolated struct UserDictionary: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var entries: [DictionaryEntry] = []

    /// The correct spellings, for the engines that do take hints.
    var vocabulary: [String] {
        entries.map { $0.write.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    // MARK: - Editing

    /// Whether a heard form can be matched as written. Punctuation around a word is ignored
    /// when matching, so a form that is only a letter and a symbol ("A+", "C#") would match
    /// the bare letter everywhere, and one with no letters at all would match nothing.
    static func isUsable(heard form: String) -> Bool {
        let pieces = form.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !pieces.isEmpty else { return false }
        return pieces.allSatisfy { piece in
            let core = split(piece).core
            return !core.isEmpty && (core.count > 1 || core == piece)
        }
    }

    /// A heard form as it is stored: single spaces, and no commas, which the word list in
    /// Settings uses to separate forms.
    static func stored(heard form: String) -> String {
        form.replacingOccurrences(of: ",", with: " ").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Adds heard forms for `write`, joining an entry that already writes it. A heard form
    /// belongs to one entry, so it leaves any other entry that had it.
    mutating func add(write: String, heard: [String]) {
        let write = write.trimmingCharacters(in: .whitespacesAndNewlines)
        var forms: [String] = []
        for form in heard.map(Self.stored) where Self.isUsable(heard: form) {
            if !forms.contains(where: { Self.key($0) == Self.key(form) }) { forms.append(form) }
        }
        guard !write.isEmpty, !forms.isEmpty else { return }
        let keys = Set(forms.map(Self.key))
        var emptied: Set<UUID> = []
        for index in entries.indices where entries[index].heard.contains(where: { keys.contains(Self.key($0)) }) {
            entries[index].heard.removeAll { keys.contains(Self.key($0)) }
            if entries[index].heard.isEmpty { emptied.insert(entries[index].id) }
        }
        if let index = entries.firstIndex(where: { $0.write.lowercased() == write.lowercased() }) {
            entries[index].write = write
            entries[index].heard += forms
            emptied.remove(entries[index].id)
        } else {
            entries.append(DictionaryEntry(write: write, heard: forms))
        }
        // Only entries this call emptied go; one typed with no heard forms yet stays.
        entries.removeAll { emptied.contains($0.id) }
    }

    /// The entry that already claims this heard form, if any.
    func entry(hearing form: String) -> DictionaryEntry? {
        let key = Self.key(form)
        guard !key.isEmpty else { return nil }
        return entries.first { $0.heard.contains { Self.key($0) == key } }
    }

    // MARK: - Applying

    /// The dictionary prepared for matching: build it once to run over many captions.
    struct Matcher: Sendable {
        /// The spelling for each heard phrase, and whether the phrase was typed with
        /// punctuation after each of its words ("Dr. Smyth").
        fileprivate var phrases: [[String]: (write: String, punctuated: [Bool])] = [:]
        /// The same phrases with their spaces closed up. The engine writes one sound either
        /// way ("shiv on", "Shivon"), so a heard form matches both.
        fileprivate var joined: [String: String] = [:]
        fileprivate var longest = 0

        /// The words with every heard form replaced. Matching ignores capitals and the
        /// punctuation around a word, takes whole words only, and prefers the longest phrase.
        /// A phrase heard as several words becomes one word spanning all of them, so the
        /// highlight still follows the speech. A possessive ending carries over; plurals are
        /// not guessed.
        func applying(to words: [TranscriptWord]) -> [TranscriptWord] {
            guard longest > 0 else { return words }
            let parts = words.map { UserDictionary.split($0.text) }
            var result: [TranscriptWord] = []
            var index = 0
            while index < words.count {
                var replaced = false
                // One word more than the longest form: a form typed as one word may be heard as two.
                var length = min(longest + 1, words.count - index)
                while length > 0, !replaced {
                    defer { length -= 1 }
                    let last = index + length - 1
                    let slice = parts[index...last]
                    guard slice.allSatisfy({ !$0.core.isEmpty }) else { continue }
                    // Punctuation opening a later word ("Jim (Kit") is never part of a name.
                    guard !slice.dropFirst().contains(where: { !$0.leading.isEmpty }) else { continue }
                    var tokens = slice.map { $0.core.lowercased() }
                    var suffix = ""
                    // Spelled with the same spaces first, then with the spaces closed up.
                    func lookUp() -> (write: String, punctuated: [Bool])? {
                        if let exact = phrases[tokens] { return exact }
                        return joined[tokens.joined()].map { ($0, Array(repeating: false, count: tokens.count)) }
                    }
                    var match = lookUp()
                    if match == nil, let possessive = UserDictionary.possessive(of: parts[last].core) {
                        tokens[tokens.count - 1] = possessive.stem.lowercased()
                        match = lookUp()
                        suffix = possessive.suffix
                    }
                    guard let match else { continue }
                    // The end of a sentence after an inner word ends the phrase ("Jim. Kit said")
                    // unless the heard form was typed with it there ("Dr. Smyth"). A comma does not.
                    let breaks = (0..<(length - 1)).contains { parts[index + $0].trailing.contains(where: { ".!?;:…".contains($0) }) && !match.punctuated[$0] }
                    guard !breaks else { continue }
                    var word = words[index]
                    word.text = parts[index].leading + match.write + suffix + parts[last].trailing
                    word.end = max(words[last].end, word.start)
                    result.append(word)
                    index = last + 1
                    replaced = true
                }
                if !replaced {
                    result.append(words[index])
                    index += 1
                }
            }
            return result
        }
    }

    func matcher() -> Matcher {
        var matcher = Matcher()
        for entry in entries {
            let write = entry.write.trimmingCharacters(in: .whitespacesAndNewlines)
            // An entry still waiting for its spelling must not delete what it hears.
            guard !write.isEmpty else { continue }
            for form in entry.heard where Self.isUsable(heard: form) {
                let pieces = form.split(whereSeparator: { $0.isWhitespace }).map { Self.split(String($0)) }
                let tokens = pieces.map { $0.core.lowercased() }
                guard !tokens.isEmpty, matcher.phrases[tokens] == nil else { continue }
                matcher.phrases[tokens] = (write, pieces.map { !$0.trailing.isEmpty })
                if matcher.joined[tokens.joined()] == nil { matcher.joined[tokens.joined()] = write }
                matcher.longest = max(matcher.longest, tokens.count)
            }
        }
        return matcher
    }

    func applying(to words: [TranscriptWord]) -> [TranscriptWord] {
        matcher().applying(to: words)
    }

    // MARK: - Marking

    /// The dictionary's spellings as they are compared, to recognize them in a caption.
    var spellingKeys: Set<String> {
        Set(entries.map { Self.key($0.write) }.filter { !$0.isEmpty })
    }

    /// Whether a caption word is one of the spellings in `keys`, whatever punctuation or
    /// possessive ending it carries.
    static func isSpelling(_ text: String, in keys: Set<String>) -> Bool {
        guard !keys.isEmpty else { return false }
        let key = Self.key(text)
        if keys.contains(key) { return true }
        for ending in ["'s", "’s"] where key.hasSuffix(ending) {
            if keys.contains(String(key.dropLast(ending.count))) { return true }
        }
        return false
    }

    /// Which of `words` are written the dictionary's way: the ones it put there, and any the
    /// engine happened to get right.
    func dictionaryWordIndices(in words: [TranscriptWord]) -> [Int] {
        let keys = spellingKeys
        return words.indices.filter { Self.isSpelling(words[$0].text, in: keys) }
    }

    // MARK: - Suggestions

    /// Words in this video that look like `heard` without being it: a different spelling, a
    /// plural, or the same word split in two. They are offered, never applied unasked, because
    /// a loose match will sooner or later be a real word.
    func suggestions(forHeard heard: String, write: String, in words: [TranscriptWord], limit: Int = 6) -> [(text: String, count: Int)] {
        let heardKey = Self.key(heard)
        let target = Array(heardKey.replacingOccurrences(of: " ", with: ""))
        guard target.count >= 4 else { return [] }
        let answer = Self.key(write).replacingOccurrences(of: " ", with: "")
        let allowed = max(1, target.count / 4)
        let claimed = Set(entries.flatMap { $0.heard.map { Self.key($0).replacingOccurrences(of: " ", with: "") } })
        let cores = words.map { Self.split($0.text).core }
        var counts: [String: (text: String, count: Int)] = [:]

        func consider(_ candidate: String, split: Bool) {
            // The cheap tests first: most of a transcript fails them at once.
            guard let first = candidate.first, first.lowercased() == String(target[0]) else { return }
            let key = candidate.lowercased()
            let joined = Array(key.replacingOccurrences(of: " ", with: ""))
            guard abs(joined.count - target.count) <= allowed, joined != target, String(joined) != answer, !claimed.contains(String(joined)) else { return }
            // Spacing alone already matches, so a two-word candidate has nothing to add.
            if split { return }
            guard Self.distance(joined, target) <= allowed else { return }
            counts[key, default: (candidate, 0)].count += 1
        }

        for (index, core) in cores.enumerated() where !core.isEmpty {
            consider(core, split: false)
            if index + 1 < cores.count, !cores[index + 1].isEmpty { consider(core + " " + cores[index + 1], split: true) }
        }
        return counts.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0.text < $1.text }.prefix(limit).map { $0 }
    }

    // MARK: - Text

    /// A heard form reduced to what is compared: lowercase words, single spaces, no outer punctuation.
    static func key(_ text: String) -> String {
        tokens(text).joined(separator: " ")
    }

    fileprivate static func tokens(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map { split(String($0)).core.lowercased() }.filter { !$0.isEmpty }
    }

    /// A word as the punctuation before it, the word, and the punctuation after: "(Shavon," is
    /// "(", "Shavon", ",". Apostrophes and hyphens inside the word stay with it.
    fileprivate static func split(_ text: String) -> (leading: String, core: String, trailing: String) {
        let characters = Array(text)
        guard let first = characters.firstIndex(where: { $0.isLetter || $0.isNumber }),
              let last = characters.lastIndex(where: { $0.isLetter || $0.isNumber }) else { return (text, "", "") }
        return (String(characters[..<first]), String(characters[first...last]), String(characters[(last + 1)...]))
    }

    fileprivate static func possessive(of core: String) -> (stem: String, suffix: String)? {
        for ending in ["'s", "’s"] where core.lowercased().hasSuffix(ending) && core.count > ending.count {
            return (String(core.dropLast(ending.count)), String(core.suffix(ending.count)))
        }
        return nil
    }

    /// Edit distance: how many single-letter changes turn one word into the other.
    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return previous[b.count]
    }
}
