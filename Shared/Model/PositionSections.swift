import Foundation

/// Where the caption position changes: from `time` until the next break, captions use `placement`.
/// Before the first break they use the video's own placement.
nonisolated struct PositionBreak: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var time: TimeInterval
    var placement: PlacementSettings
}

/// One row of the caption list once positions are in play: a caption, or the divider that
/// opens a section. Sections count from 0, the stretch before the first break.
nonisolated enum PositionListRow: Hashable, Sendable {
    case divider(PositionBreak, section: Int)
    case caption(index: Int, section: Int)
}

nonisolated extension Array where Element == PositionBreak {
    /// The section `time` falls in: 0 before the first break, then one more per break passed.
    /// A break at exactly `time` counts. The breaks are kept in time order.
    func sectionIndex(at time: TimeInterval) -> Int {
        var index = 0
        for position in self where position.time <= time { index += 1 }
        return index
    }

    /// The captions in order, with a divider before the first caption that starts at or after
    /// each break. A break nothing starts after still gets its divider, at the end.
    func listRows(for captions: [Caption]) -> [PositionListRow] {
        var rows: [PositionListRow] = []
        var next = 0
        for (index, caption) in captions.enumerated() {
            while next < count, self[next].time <= caption.start {
                rows.append(.divider(self[next], section: next + 1))
                next += 1
            }
            rows.append(.caption(index: index, section: next))
        }
        while next < count {
            rows.append(.divider(self[next], section: next + 1))
            next += 1
        }
        return rows
    }
}
