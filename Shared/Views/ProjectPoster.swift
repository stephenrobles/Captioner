import SwiftUI

/// A saved project's poster frame, cropped to a rounded square; a document glyph when it has none.
struct ProjectPoster: View {
    let entry: RecentProjects.Entry

    var body: some View {
        // Reading the version makes the poster redraw when the project is saved again.
        let _ = RecentProjects.shared.posterVersion
        GeometryReader { geometry in
            Group {
                if let image = RecentProjects.shared.poster(for: entry) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Color.accentColor.opacity(0.14)
                        Image(systemName: "captions.bubble")
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: min(geometry.size.width, geometry.size.height) * 0.2, style: .continuous))
        }
    }
}
