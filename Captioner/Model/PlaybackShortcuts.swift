import Foundation

/// How the keyboard drives playback.
nonisolated enum ControlStyle: String, Codable, CaseIterable, Sendable {
    /// Plain keys play whenever no text box has the cursor.
    case editor
    /// Only the menu shortcuts, as in earlier versions.
    case classic

    var title: String {
        switch self {
        case .editor: "Editor keys"
        case .classic: "Classic"
        }
    }

    var detail: String {
        switch self {
        case .editor: "Space, J, K, L and the arrow keys control playback whenever you are not typing in a text box. Click outside a caption, or press Return or Esc, to finish typing."
        case .classic: "Only the shortcuts in the Playback menu, such as ⌥Space. Return keeps the cursor in the caption."
        }
    }
}

/// Something a key can do to the player.
nonisolated enum PlaybackAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case playPause, playForward, playReverse, stop, skipBack, skipForward, previousFrame, nextFrame, previousCaption, nextCaption

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playPause: "Play / Pause"
        case .playForward: "Play Forward"
        case .playReverse: "Play Reverse"
        case .stop: "Stop"
        case .skipBack: "Skip Back"
        case .skipForward: "Skip Forward"
        case .previousFrame: "Previous Frame"
        case .nextFrame: "Next Frame"
        case .previousCaption: "Previous Caption"
        case .nextCaption: "Next Caption"
        }
    }

    /// A note shown beside the action in Settings.
    var detail: String? {
        switch self {
        case .playForward, .playReverse: "Press again for double speed"
        default: nil
        }
    }

    var defaultCombo: KeyCombo {
        switch self {
        case .playPause: KeyCombo(keyCode: 49, modifiers: 0, key: " ")
        case .playForward: KeyCombo(keyCode: 37, modifiers: 0, key: "l")
        case .playReverse: KeyCombo(keyCode: 38, modifiers: 0, key: "j")
        case .stop: KeyCombo(keyCode: 40, modifiers: 0, key: "k")
        case .skipBack: KeyCombo(keyCode: 123, modifiers: KeyCombo.shift, key: "\u{F702}")
        case .skipForward: KeyCombo(keyCode: 124, modifiers: KeyCombo.shift, key: "\u{F703}")
        case .previousFrame: KeyCombo(keyCode: 123, modifiers: 0, key: "\u{F702}")
        case .nextFrame: KeyCombo(keyCode: 124, modifiers: 0, key: "\u{F703}")
        case .previousCaption: KeyCombo(keyCode: 126, modifiers: 0, key: "\u{F700}")
        case .nextCaption: KeyCombo(keyCode: 125, modifiers: 0, key: "\u{F701}")
        }
    }

    /// Whether holding the key down keeps doing it. Stepping does; starting playback does not.
    var repeats: Bool {
        switch self {
        case .playPause, .playForward, .playReverse, .stop: false
        default: true
        }
    }
}

/// A key with its modifiers. Two combos are the same when the physical key and the modifiers
/// match; `key` is only there to compare with menu shortcuts and to show.
nonisolated struct KeyCombo: Codable, Hashable, Sendable {
    var keyCode: UInt16
    /// The shift, control, option and command bits of `NSEvent.ModifierFlags`.
    var modifiers: UInt
    /// The character the key types without modifiers, lowercased.
    var key: String = ""

    static let shift: UInt = 1 << 17
    static let control: UInt = 1 << 18
    static let option: UInt = 1 << 19
    static let command: UInt = 1 << 20
    static let allModifiers = shift | control | option | command

    static let escapeKeyCode: UInt16 = 53
    static let returnKeyCode: UInt16 = 36
    static let deleteKeyCode: UInt16 = 51

    init(keyCode: UInt16, modifiers: UInt, key: String = "") {
        self.keyCode = keyCode
        self.modifiers = modifiers & Self.allModifiers
        self.key = key.lowercased()
    }

    static func == (lhs: KeyCombo, rhs: KeyCombo) -> Bool {
        lhs.keyCode == rhs.keyCode && lhs.modifiers == rhs.modifiers
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(keyCode)
        hasher.combine(modifiers)
    }

    /// A shortcut with ⌘, ⌥ or ⌃ cannot be mistaken for typing, so it works in a text box too.
    var worksWhileTyping: Bool {
        modifiers & (Self.command | Self.option | Self.control) != 0
    }

    var display: String {
        var text = ""
        if modifiers & Self.control != 0 { text += "⌃" }
        if modifiers & Self.option != 0 { text += "⌥" }
        if modifiers & Self.shift != 0 { text += "⇧" }
        if modifiers & Self.command != 0 { text += "⌘" }
        return text + keyName
    }

    private var keyName: String {
        switch keyCode {
        case 49: "Space"
        case 123: "←"
        case 124: "→"
        case 125: "↓"
        case 126: "↑"
        case 36, 76: "Return"
        case 48: "Tab"
        case 51: "Delete"
        case 53: "Esc"
        case 115: "Home"
        case 119: "End"
        case 116: "Page Up"
        case 121: "Page Down"
        default: key.isEmpty ? "Key \(keyCode)" : key.uppercased()
        }
    }
}

/// The key for each playback action; an action can be left without one.
nonisolated struct PlaybackShortcuts: Codable, Equatable, Sendable {
    private var combos: [PlaybackAction: KeyCombo]

    static let `default` = PlaybackShortcuts(combos: Dictionary(uniqueKeysWithValues: PlaybackAction.allCases.map { ($0, $0.defaultCombo) }))

    private init(combos: [PlaybackAction: KeyCombo]) {
        self.combos = combos
    }

    subscript(action: PlaybackAction) -> KeyCombo? {
        get { combos[action] }
        set { combos[action] = newValue }
    }

    func action(for combo: KeyCombo) -> PlaybackAction? {
        PlaybackAction.allCases.first { combos[$0] == combo }
    }

    private struct ActionKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ action: PlaybackAction) { stringValue = action.rawValue }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    /// An action missing from saved data (one added in a later version) gets its default key;
    /// one saved as null was cleared on purpose and stays without a key.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: ActionKey.self)
        var combos: [PlaybackAction: KeyCombo] = [:]
        for action in PlaybackAction.allCases {
            let key = ActionKey(action)
            if !container.contains(key) {
                combos[action] = action.defaultCombo
            } else if try !container.decodeNil(forKey: key) {
                combos[action] = try container.decode(KeyCombo.self, forKey: key)
            }
        }
        self.combos = combos
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: ActionKey.self)
        for action in PlaybackAction.allCases {
            if let combo = combos[action] {
                try container.encode(combo, forKey: ActionKey(action))
            } else {
                try container.encodeNil(forKey: ActionKey(action))
            }
        }
    }
}

/// A shortcut one of the app's menu commands already uses.
nonisolated struct MenuShortcut: Sendable {
    var title: String
    /// The key equivalent, lowercased.
    var key: String
    var modifiers: UInt
}

/// Why a shortcut cannot simply be given to a playback action.
nonisolated enum ShortcutConflict: Equatable, Sendable {
    /// A menu command, by title.
    case menu(String)
    /// One of the shortcuts macOS itself reserves.
    case system
    case action(PlaybackAction)
}

/// What to do with a key press.
nonisolated enum KeyDecision: Equatable, Sendable {
    /// Leave it to whatever has the keyboard.
    case pass
    /// Take it and do nothing: a held key that should act only once.
    case swallow
    case perform(PlaybackAction)
    /// Take it and end the text edit.
    case releaseCursor
    /// Let the text box have it, then end the edit.
    case passThenReleaseCursor
}

nonisolated enum ShortcutRules {
    /// What stands in the way of giving `combo` to `action`: a menu command first, then a
    /// macOS shortcut, then another playback action.
    static func conflict(for combo: KeyCombo, assigningTo action: PlaybackAction, in shortcuts: PlaybackShortcuts,
                         menu: [MenuShortcut], system: [KeyCombo]) -> ShortcutConflict? {
        if !combo.key.isEmpty, let item = menu.first(where: { $0.key == combo.key && $0.modifiers & KeyCombo.allModifiers == combo.modifiers }) {
            return .menu(item.title)
        }
        if system.contains(combo) { return .system }
        if let other = shortcuts.action(for: combo), other != action { return .action(other) }
        return nil
    }

    /// The one rule: with the cursor in a text box keys type, otherwise they drive playback.
    static func decision(combo: KeyCombo, isRepeat: Bool, isTyping: Bool, hasMarkedText: Bool, style: ControlStyle,
                         shortcuts: PlaybackShortcuts) -> KeyDecision {
        guard style == .editor else { return .pass }
        let action = shortcuts.action(for: combo)
        if isTyping {
            // An input method is composing: every key belongs to it.
            if hasMarkedText { return .pass }
            if combo.modifiers == 0, combo.keyCode == KeyCombo.escapeKeyCode { return .releaseCursor }
            if combo.modifiers == 0, combo.keyCode == KeyCombo.returnKeyCode { return .passThenReleaseCursor }
            guard let action, combo.worksWhileTyping else { return .pass }
            return isRepeat && !action.repeats ? .swallow : .perform(action)
        }
        guard let action else { return .pass }
        return isRepeat && !action.repeats ? .swallow : .perform(action)
    }
}
