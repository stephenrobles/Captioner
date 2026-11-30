import SwiftUI
import UniformTypeIdentifiers

/// The colour that marks a position section in the caption list and on the timeline.
enum PositionSectionColor {
    private static let palette: [Color] = [.orange, .indigo, .teal, .pink, .brown, .mint]

    static func color(forSection index: Int) -> Color {
        palette[max(0, index) % palette.count]
    }
}

/// The line in the caption list where a new position begins.
struct PositionDividerRow: View {
    let number: Int
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            line
            Text("Position \(number)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
                .fixedSize()
            line
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .contentShape(Rectangle())
    }

    private var line: some View {
        Rectangle()
            .fill(color.opacity(0.6))
            .frame(height: 1)
    }
}

#if os(macOS)
/// What is carried while a position divider is dragged up or down the caption list.
struct PositionBreakDrag: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .positionBreak)
    }
}

extension UTType {
    /// Declared in Info.plist; private to the app, so a divider cannot be dropped anywhere else.
    static let positionBreak = UTType(exportedAs: "fm.beard.Captioner.position-break")
}

/// Lets a caption row take a dragged position divider: dropping it makes the position begin
/// at that caption. A line across the top of the row shows where it will land.
struct PositionBreakDropTarget: ViewModifier {
    let item: CaptionItem
    let caption: Caption
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if isTargeted {
                    Rectangle()
                        .fill(Color.accentColor)
                        .frame(height: 2)
                        .offset(y: -2)
                }
            }
            .dropDestination(for: PositionBreakDrag.self) { drags, _ in
                guard let drag = drags.first else { return false }
                return item.movePositionBreak(drag.id, toCaption: caption.id)
            } isTargeted: { isTargeted = $0 }
    }
}
#endif
