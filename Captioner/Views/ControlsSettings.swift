import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Settings › Controls: how the keyboard drives playback, the key for each action, and how far
/// a skip moves.
struct ControlsSettings: View {
    @Bindable private var settings = ControlSettings.shared
    @State private var recording: PlaybackAction?
    @State private var notice: Notice?
    @State private var monitor: Any?

    /// What came of the last key recorded for an action: refused, or waiting for a decision.
    private struct Notice: Equatable {
        var action: PlaybackAction
        var combo: KeyCombo
        var conflict: ShortcutConflict
    }

    var body: some View {
        Form {
            Section("Keyboard Controls") {
                Picker("Style", selection: $settings.style) {
                    ForEach(ControlStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(settings.style.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(PlaybackAction.allCases) { action in
                    row(for: action)
                }
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("Click a shortcut and press the new key; Esc cancels and Delete removes it. A shortcut with ⌘, ⌥ or ⌃ also works while you are typing. Captioner checks its own menus and the macOS keyboard shortcuts; it cannot see shortcuts that other apps register.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(settings.style == .classic)
            Section {
                LabeledContent("Skip interval") {
                    Stepper(value: $settings.skipInterval, in: ControlSettings.skipIntervalRange, step: 1) {
                        Text(settings.skipInterval == 1 ? "1 second" : "\(Int(settings.skipInterval)) seconds")
                            .monospacedDigit()
                    }
                }
                Text("How far Skip Back and Skip Forward move, here and in the Playback menu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Spacer()
                    Button("Reset to Defaults") {
                        stopRecording()
                        notice = nil
                        settings.resetToDefaults()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.style) { _, _ in stopRecording(); notice = nil }
        .onDisappear { stopRecording() }
    }

    // MARK: - Rows

    @ViewBuilder
    private func row(for action: PlaybackAction) -> some View {
        LabeledContent {
            HStack(spacing: 6) {
                Button {
                    recording == action ? stopRecording() : startRecording(action)
                } label: {
                    Text(recording == action ? "Press a key…" : settings.shortcuts[action]?.display ?? "None")
                        .monospacedDigit()
                        .frame(minWidth: 86)
                        .foregroundStyle(recording == action ? Color.accentColor : settings.shortcuts[action] == nil ? Color.secondary : Color.primary)
                }
                .help("Click, then press the key for \(action.title)")
                Button {
                    stopRecording()
                    notice = nil
                    settings.shortcuts[action] = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .opacity(settings.shortcuts[action] == nil ? 0 : 1)
                .disabled(settings.shortcuts[action] == nil)
                .help("Remove this shortcut")
            }
        } label: {
            Text(action.title)
            if let detail = action.detail {
                Text(detail)
            }
        }
        if let notice, notice.action == action {
            noticeView(notice)
        }
    }

    @ViewBuilder
    private func noticeView(_ notice: Notice) -> some View {
        switch notice.conflict {
        case .menu(let title):
            Label("\(notice.combo.display) is already used by the menu command “\(title)”. Pick another key.", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
        case .system:
            Label("\(notice.combo.display) is used by a macOS keyboard shortcut (System Settings › Keyboard › Keyboard Shortcuts). Pick another key, or turn that shortcut off there.", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
        case .action(let other):
            HStack {
                Label("\(notice.combo.display) is already used by \(other.title).", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Spacer()
                Button("Cancel") { self.notice = nil }
                    .controlSize(.small)
                Button("Replace") {
                    settings.shortcuts[other] = nil
                    settings.shortcuts[notice.action] = notice.combo
                    self.notice = nil
                }
                .controlSize(.small)
            }
        }
    }

    // MARK: - Recording

    private func startRecording(_ action: PlaybackAction) {
        stopRecording()
        notice = nil
        recording = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { record(event) }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
    }

    private func record(_ event: NSEvent) {
        guard let action = recording else { return }
        let combo = KeyCombo(keyCode: event.keyCode, modifiers: event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue,
                             key: event.charactersIgnoringModifiers ?? "")
        stopRecording()
        if combo.modifiers == 0, combo.keyCode == KeyCombo.escapeKeyCode { return }
        if combo.modifiers == 0, combo.keyCode == KeyCombo.deleteKeyCode {
            settings.shortcuts[action] = nil
            return
        }
        if let conflict = ShortcutRules.conflict(for: combo, assigningTo: action, in: settings.shortcuts,
                                                 menu: TakenShortcuts.menu(), system: TakenShortcuts.system()) {
            notice = Notice(action: action, combo: combo, conflict: conflict)
        } else {
            settings.shortcuts[action] = combo
        }
    }
}

/// The shortcuts already spoken for: the app's own menu commands and the ones macOS reserves.
enum TakenShortcuts {
    /// Every menu command with a key equivalent.
    static func menu() -> [MenuShortcut] {
        var found: [MenuShortcut] = []
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                if let submenu = item.submenu { walk(submenu) }
                let key = item.keyEquivalent
                guard !key.isEmpty, !item.isSeparatorItem else { continue }
                var modifiers = item.keyEquivalentModifierMask.rawValue & KeyCombo.allModifiers
                // An uppercase key equivalent means Shift, even when the mask does not say so.
                if key != key.lowercased() { modifiers |= KeyCombo.shift }
                found.append(MenuShortcut(title: item.title, key: key.lowercased(), modifiers: modifiers))
            }
        }
        if let main = NSApp.mainMenu { walk(main) }
        return found
    }

    /// The enabled shortcuts from System Settings › Keyboard › Keyboard Shortcuts.
    static func system() -> [KeyCombo] {
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr, let entries = unmanaged?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let code = entry[kHISymbolicHotKeyCode as String] as? Int,
                  let carbon = entry[kHISymbolicHotKeyModifiers as String] as? Int else { return nil }
            var modifiers: UInt = 0
            if carbon & cmdKey != 0 { modifiers |= KeyCombo.command }
            if carbon & shiftKey != 0 { modifiers |= KeyCombo.shift }
            if carbon & optionKey != 0 { modifiers |= KeyCombo.option }
            if carbon & controlKey != 0 { modifiers |= KeyCombo.control }
            return KeyCombo(keyCode: UInt16(truncatingIfNeeded: code), modifiers: modifiers)
        }
    }
}
