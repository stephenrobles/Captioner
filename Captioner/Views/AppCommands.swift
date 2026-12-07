import AppKit
import SwiftUI

struct AppCommands: Commands {
    let updater: AppUpdater
    let queue: CaptionQueue
    let appState: AppState

    private var selected: CaptionItem? { queue.selected }
    private var recents: RecentProjects { RecentProjects.shared }
    private var player: PlayerController { appState.player }
    /// "5 Seconds", from the skip interval in Settings › Controls.
    private var skipTitle: String {
        let seconds = Int(ControlSettings.shared.skipInterval.rounded())
        return seconds == 1 ? "1 Second" : "\(seconds) Seconds"
    }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }

        CommandGroup(replacing: .newItem) {
            Button("Add Videos…") { queue.openPanel() }
                .keyboardShortcut("o")
            Button("Open Project…") { queue.openProjectPanel() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Menu("Open Recent") {
                ForEach(recents.entries) { entry in
                    Button(entry.name) { queue.openRecent(entry) }
                }
                if !recents.entries.isEmpty { Divider() }
                Button("Clear Menu") { recents.clear() }
                    .disabled(recents.entries.isEmpty)
            }
        }

        CommandGroup(replacing: .saveItem) {
            Button(selected?.projectURL == nil ? "Save Project…" : "Save Project") { if let selected { queue.saveProject(selected) } }
                .keyboardShortcut("s")
                .disabled(selected == nil || selected?.info == nil)
            Button("Save Project As…") { if let selected { queue.saveProject(selected, saveAs: true) } }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(selected == nil || selected?.info == nil)
            Divider()
            Button("Export Selected Video") { if let id = queue.selectedID { queue.export([id]) } }
                .keyboardShortcut("e")
                .disabled(!(selected?.hasCaptions ?? false) || (selected?.status.isBusy ?? true))
            Button("Export Captions Only (Transparent)") { if let id = queue.selectedID { queue.export([id], captionsOnly: true) } }
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(!(selected?.hasCaptions ?? false) || (selected?.status.isBusy ?? true))
            Button("Export All") { queue.exportAll() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!queue.items.contains { $0.hasCaptions && !$0.status.isBusy })
            Menu("Save Captions As") {
                ForEach(SubtitleWriter.Format.allCases) { format in
                    Button(format.title) { if let selected { CaptionFileExport.save(selected, format: format) } }
                }
            }
            .disabled(!(selected?.hasCaptions ?? false) || (selected?.status.isBusy ?? true))
            Divider()
            Button("Remove from Queue") { if let id = queue.selectedID { queue.remove([id]) } }
                .keyboardShortcut(.delete, modifiers: [.command])
                .disabled(selected == nil)
        }

        CommandMenu("Captions") {
            Button("Generate Captions Again") { if let selected { queue.transcribeAgain(selected) } }
                .disabled(selected == nil || (selected?.status.isBusy ?? true))
            Button("Rebuild Captions from Transcript") { selected?.rebuildCaptions() }
                .disabled(!(selected?.hasEdits ?? false))
            Button("Identify Speakers") {
                guard let selected else { return }
                if selected.speakerMode.isOn { selected.detectSpeakers() } else { selected.speakerMode = .automatic }
            }
            .disabled(!(selected?.hasCaptions ?? false) || (selected?.status.isBusy ?? true) || (selected?.isDetectingSpeakers ?? false))
            Divider()
            Button("Caption Styles…") { appState.showGallery = true }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(selected == nil)
            Button("Apply Style to All Videos") {
                guard let selected else { return }
                for other in queue.items where other !== selected {
                    other.style = selected.style
                    other.forgetEdits()
                    other.placement = selected.placement
                    other.textOptions = selected.textOptions
                    other.watermark = selected.watermark
                    other.speakerMode = selected.speakerMode
                }
            }
            .disabled(selected == nil || queue.items.count < 2)
        }

        CommandMenu("Playback") {
            Button(player.isPlaying ? "Pause" : "Play") { player.togglePlayback() }
                .keyboardShortcut(.space, modifiers: [.option])
                .disabled(!player.isLoaded)
            Button("Skip Back \(skipTitle)") { player.skip(by: -ControlSettings.shared.skipInterval) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(!player.isLoaded)
            Button("Skip Forward \(skipTitle)") { player.skip(by: ControlSettings.shared.skipInterval) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(!player.isLoaded)
            Button("Go to Start") { player.seek(to: 0) }
                .keyboardShortcut(.home, modifiers: [])
                .disabled(!player.isLoaded)
        }

        CommandGroup(after: .toolbar) {
            Button(appState.showInspector ? "Hide Inspector" : "Show Inspector") { appState.showInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
            Button(AppSettings.shared.showTimeline ? "Hide Timeline" : "Show Timeline") { AppSettings.shared.showTimeline.toggle() }
                .keyboardShortcut("t", modifiers: [.command, .option])
            Divider()
        }
    }
}
