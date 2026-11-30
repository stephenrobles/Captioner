import SwiftUI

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
