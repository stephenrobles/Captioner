import SwiftUI

/// Where the captions sit, for 16:9 and 9:16 frames.
struct PositionSheet: View {
    @Bindable var item: CaptionItem
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @State private var orientation: FrameOrientation?
    /// The position being edited: the one at the playhead when the sheet opened. A video with
    /// no position breaks has only section 0.
    @State private var section: Int?

    var body: some View {
        let current = orientation ?? item.orientation
        let editing = item.positionBreaks.isEmpty ? 0 : min(section ?? item.sectionIndex(at: appState.player.currentTime), item.positionBreaks.count)
        let binding = Binding(get: { item.placement(inSection: editing)[current] }, set: { newValue in
            var settings = item.placement(inSection: editing)
            settings[current] = newValue
            item.setPlacement(settings, inSection: editing)
            // New videos start from the video's own position, not from a later section's.
            if editing == 0 { AppSettings.shared.placement = item.placement }
        })
        NavigationStack {
            Form {
                Section {
                    Picker("Frame", selection: Binding(get: { current }, set: { orientation = $0 })) {
                        ForEach(FrameOrientation.allCases, id: \.self) { o in
                            Text(o == item.orientation ? "\(o.title) (this video)" : o.title).tag(o)
                        }
                    }
                    .pickerStyle(.segmented)
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Vertical")
                            Spacer()
                            Text("\(Int(binding.wrappedValue.vertical * 100))%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: binding.vertical, in: 0.05...0.97)
                    }
                    Picker("Alignment", selection: binding.alignment) {
                        ForEach(CaptionAlignment.allCases, id: \.self) { alignment in
                            Image(systemName: alignment.symbolName).tag(alignment)
                        }
                    }
                    .pickerStyle(.segmented)
                    VStack(alignment: .leading) {
                        Text("Side margin")
                        Slider(value: binding.horizontalInset, in: 0...0.2)
                    }
                    VStack(alignment: .leading) {
                        Text("Max width")
                        Slider(value: binding.maxWidth, in: 0.4...1)
                    }
                } footer: {
                    if item.positionBreaks.isEmpty {
                        Text("You can also drag the caption in the preview. Each frame shape remembers its own position. To move the captions partway through the video, touch and hold a caption in the list and choose Start New Position Here.")
                    } else {
                        Text("This video has \(item.positionBreaks.count + 1) positions. Changes apply to position \(editing + 1), the one at the playhead.")
                    }
                }
                Section {
                    Button("Reset to Default") {
                        binding.wrappedValue = current == .portrait ? .portraitDefault : .landscapeDefault
                    }
                }
            }
            .navigationTitle(item.positionBreaks.isEmpty ? "Position" : "Position \(editing + 1)")
            .onAppear { if section == nil { section = item.sectionIndex(at: appState.player.currentTime) } }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
