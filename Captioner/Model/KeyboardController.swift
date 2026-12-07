import AppKit

/// Routes key presses in the main window: with the cursor in a text box they type, otherwise
/// they drive the player (Space, J, K, L and the rest of `PlaybackAction`). Also lets go of
/// the cursor when the click lands outside a text box, so a click on the video or the timeline
/// is enough to get the playback keys back.
@MainActor
final class KeyboardController {
    static let shared = KeyboardController()

    private var appState: AppState?
    private var queue: CaptionQueue?
    private var monitors: [Any] = []
    /// The list the last click landed in, if any. A list that merely has the keyboard, as the
    /// queue does when the window opens, does not keep the arrow keys; one that was clicked does.
    private weak var clickedList: NSTableView?
    private var settings: ControlSettings { ControlSettings.shared }

    func install(appState: AppState, queue: CaptionQueue) {
        self.appState = appState
        self.queue = queue
        guard monitors.isEmpty else { return }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleKey(event) ?? event }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleMouseDown(event) }
            return event
        }) { monitors.append(monitor) }
    }

    /// The main window, when the key press is going to it and no sheet covers it. A key press
    /// is delivered to the window that has the keyboard, so Settings, alerts and file panels,
    /// which are windows of their own, never get playback keys.
    private func mainWindow(for event: NSEvent) -> NSWindow? {
        guard let window = event.window, window.attachedSheet == nil, Self.isMain(window) else { return nil }
        return window
    }

    static func isMain(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue.hasPrefix("main") ?? false
    }

    /// The text being edited, if a text box has the cursor.
    private func editedText(in window: NSWindow) -> NSText? {
        window.firstResponder as? NSText
    }

    /// What else might want the key: the queue list, once it has been clicked, moves through
    /// its videos with the arrows, and a control reached with the keyboard keeps its own keys.
    private func focus(in window: NSWindow) -> KeyFocus {
        switch window.firstResponder {
        case let table as NSTableView: table === clickedList && table.selectedRow >= 0 ? .list : .none
        case is NSControl: .control
        default: .none
        }
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard let window = mainWindow(for: event) else { return event }
        let combo = KeyCombo(keyCode: event.keyCode, modifiers: event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue,
                             key: event.charactersIgnoringModifiers ?? "")
        let text = editedText(in: window)
        let decision = ShortcutRules.decision(combo: combo, isRepeat: event.isARepeat, isTyping: text != nil,
                                              hasMarkedText: (text as? NSTextView)?.hasMarkedText() ?? false,
                                              style: settings.style, shortcuts: settings.shortcuts, focus: focus(in: window))
        switch decision {
        case .pass:
            return event
        case .swallow:
            return nil
        case .perform(let action):
            guard appState?.player.isLoaded ?? false else { return event }
            perform(action)
            return nil
        case .releaseCursor:
            window.makeFirstResponder(nil)
            return nil
        case .passThenReleaseCursor:
            // The text box saves on Return; let go of it once it has.
            DispatchQueue.main.async { [weak window] in
                if let window, window.firstResponder is NSText { window.makeFirstResponder(nil) }
            }
            return event
        }
    }

    private func handleMouseDown(_ event: NSEvent) {
        guard settings.style == .editor, let window = event.window, Self.isMain(window), window.attachedSheet == nil else { return }
        // A click in a text box, a list or a control is a click to use it; anywhere else, the
        // video or the timeline say, hands the keys back to the player.
        clickedList = nil
        var view = window.contentView?.superview?.hitTest(event.locationInWindow) ?? window.contentView?.hitTest(event.locationInWindow)
        while let current = view {
            if let table = current as? NSTableView {
                clickedList = table
                return
            }
            if current is NSText || current is NSControl { return }
            view = current.superview
        }
        if window.firstResponder !== window { window.makeFirstResponder(nil) }
    }

    func perform(_ action: PlaybackAction) {
        guard let player = appState?.player, player.isLoaded else { return }
        switch action {
        case .playPause: player.togglePlayback()
        case .playForward: player.shuttle(forward: true)
        case .playReverse: player.shuttle(forward: false)
        case .stop: player.stop()
        case .skipBack: player.skip(by: -settings.skipInterval)
        case .skipForward: player.skip(by: settings.skipInterval)
        case .previousFrame: player.stepFrame(by: -1)
        case .nextFrame: player.stepFrame(by: 1)
        case .previousCaption: moveCaption(by: -1)
        case .nextCaption: moveCaption(by: 1)
        case .startPosition: startPosition()
        }
    }

    /// Starts a new caption position at the caption under the playhead, as the caption list's
    /// "Start New Position Here" does. Beeps where one cannot start: at the first caption, or
    /// where a position already begins.
    private func startPosition() {
        guard let appState, let item = queue?.selected,
              let index = ShortcutRules.captionTarget(starts: item.captions.map(\.start), time: appState.player.currentTime, offset: 0),
              item.canStartPosition(at: item.captions[index].id) else {
            NSSound.beep()
            return
        }
        item.startPosition(at: item.captions[index].id)
        appState.selectedCaptionID = item.captions[index].id
    }

    /// Jumps to the caption before or after the one at the playhead and selects it.
    private func moveCaption(by offset: Int) {
        guard let appState, let captions = queue?.selected?.captions,
              let target = ShortcutRules.captionTarget(starts: captions.map(\.start), time: appState.player.currentTime, offset: offset) else { return }
        appState.selectedCaptionID = captions[target].id
        appState.player.seek(to: captions[target].start)
    }

    #if DEBUG
    /// Development aid for CAPTIONER_DEBUG_KEYS: posts key presses to the main window as if typed.
    /// A press can carry modifiers, as in shift+left; an unknown name is a one-second wait.
    func debugPress(_ list: String) async {
        let codes: [String: UInt16] = ["space": 49, "left": 123, "right": 124, "down": 125, "up": 126, "esc": 53, "return": 36,
                                       "j": 38, "k": 40, "l": 37, "b": 11, "z": 6]
        let flags: [String: NSEvent.ModifierFlags] = ["cmd": .command, "shift": .shift, "opt": .option, "ctrl": .control]
        NSApp.activate()
        for press in list.split(separator: ",").map({ $0.lowercased() }) {
            try? await Task.sleep(for: .seconds(1))
            // "undo" and "redo" go straight to the window's undo manager: menu shortcuts are not
            // delivered while the app is in the background, as it is in a capture run.
            if press == "undo" || press == "redo" {
                let manager = NSApp.windows.first(where: Self.isMain)?.undoManager
                if press == "undo" { manager?.undo() } else { manager?.redo() }
                continue
            }
            let parts = press.split(separator: "+").map(String.init)
            guard let name = parts.last, let code = codes[name], let window = NSApp.windows.first(where: Self.isMain) else { continue }
            let modifiers = parts.dropLast().reduce(into: NSEvent.ModifierFlags()) { $0.formUnion(flags[$1] ?? []) }
            window.makeKey()
            let characters = name.count == 1 ? name : name == "space" ? " " : ""
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, characters: characters,
                                            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) {
                NSApp.postEvent(event, atStart: false)
            }
        }
    }
    #endif
}
