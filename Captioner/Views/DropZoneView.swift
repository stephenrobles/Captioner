import SwiftUI

struct DropZoneView: View {
    let onChoose: () -> Void
    let onOpenProject: () -> Void
    let onOpenRecent: (RecentProjects.Entry) -> Void

    @Bindable private var settings = AppSettings.shared
    private var recents: RecentProjects { RecentProjects.shared }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                        .frame(width: 148, height: 148)
                    Image(systemName: "captions.bubble.fill")
                        .font(.system(size: 54, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
                VStack(spacing: 8) {
                    Text("Drop videos to add captions")
                        .font(.title2.weight(.semibold))
                    Text("MP4, MOV and anything else QuickTime plays. Speech is recognized on this Mac; nothing is uploaded. Each video is exported as a new file with the captions burned in.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 440)
                }
                HStack(spacing: 10) {
                    Button("Choose Videos…", action: onChoose)
                        .buttonStyle(.borderedProminent)
                    Button("Open Project…", action: onOpenProject)
                }
                .controlSize(.large)
                HStack(spacing: 6) {
                    Text("Spoken language")
                        .foregroundStyle(.secondary)
                    LanguagePicker(selection: $settings.localeIdentifier)
                        .labelsHidden()
                        .fixedSize()
                }
                .font(.callout)
                .help("The language of the speech in the videos you add. Each video can be changed in the inspector.")
                if !settings.dictionaries.isEmpty {
                    HStack(spacing: 6) {
                        Text("Dictionary")
                            .foregroundStyle(.secondary)
                        // Read through the list, so a default whose dictionary is gone shows as None.
                        Picker("Dictionary", selection: Binding(get: { settings.dictionary(settings.defaultDictionaryID)?.id },
                                                                set: { settings.defaultDictionaryID = $0 })) {
                            Text("None").tag(UUID?.none)
                            ForEach(settings.dictionaries) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    .font(.callout)
                    .help("The dictionary of tricky words for the videos you add. Each video can be changed in the inspector.")
                }
                if !recents.entries.isEmpty {
                    recentProjects
                        .padding(.top, 8)
                }
            }
            .padding(40)
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center) { length, _ in max(length, 0) }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var recentProjects: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Recent Projects")
                .font(.headline)
                .padding(.leading, 10)
            VStack(spacing: 0) {
                ForEach(recents.entries.prefix(6)) { entry in
                    RecentProjectRow(entry: entry) { onOpenRecent(entry) }
                        .contextMenu {
                            Button("Show in Finder") {
                                if let url = entry.file.resolve() { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            }
                            Button("Remove from Recents") { recents.remove(entry.id) }
                        }
                }
            }
            .padding(4)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .frame(maxWidth: 460)
    }
}

/// One saved project: its poster frame, name, and what is in it.
struct RecentProjectRow: View {
    let entry: RecentProjects.Entry
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ProjectPoster(entry: entry)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .lineLimit(1)
                    Text(entry.longSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                Text(entry.date, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(hovering ? Color.primary.opacity(0.07) : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
