import SwiftUI

/// Names a project and saves it in Captioner's Projects folder. Once saved, the video's
/// changes go to that file by themselves.
struct ProjectSaveSheet: View {
    let item: CaptionItem
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var includeVideo: Bool
    @State private var isSaving = false
    @State private var failure: String?
    @FocusState private var nameFocused: Bool

    init(item: CaptionItem) {
        self.item = item
        _name = State(initialValue: item.projectName ?? item.name)
        _includeVideo = State(initialValue: item.projectIncludesVideo)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Project name", text: $name)
                        .focused($nameFocused)
                        .submitLabel(.done)
                } footer: {
                    Text("Saved in Captioner's Projects folder, which the Files app shows under On My \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"). After this, your changes save themselves.")
                }
                Section {
                    Toggle("Include the video", isOn: $includeVideo)
                } footer: {
                    Text("Makes one larger file (\(ByteCountFormatter.string(fromByteCount: item.videoByteCount, countStyle: .file))) that opens on another iPhone, iPad, Mac or Android phone. Without it, the project uses the copy of the video Captioner keeps on this device.")
                }
                if let failure {
                    Section {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("Save Project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { save() }
                            .disabled(trimmedName.isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        isSaving = true
        failure = nil
        let url = MediaImporter.projectURL(named: trimmedName, replacing: item.projectURL)
        Task {
            do {
                try await item.saveProject(to: url, includingVideo: includeVideo)
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
            isSaving = false
        }
    }
}

/// One saved project in the home screen's list.
struct RecentProjectRowMobile: View {
    let entry: RecentProjects.Entry

    var body: some View {
        HStack(spacing: 12) {
            ProjectPoster(entry: entry)
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(entry.name)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if entry.includesVideo {
                        // The project carries its video with it.
                        Image(systemName: "film")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Video included")
                    }
                }
                Text(entry.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(entry.date, format: .relative(presentation: .named))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}
