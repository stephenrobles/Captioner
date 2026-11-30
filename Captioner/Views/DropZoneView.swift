import SwiftUI

struct DropZoneView: View {
    let onChoose: () -> Void

    @Bindable private var settings = AppSettings.shared

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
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
            Button("Choose Videos…", action: onChoose)
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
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
            Spacer()
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
