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

    /// Keeps a break on the caption it was started at when that caption's start moves, so
    /// retiming the first caption of a section never drops it into the section before. The
    /// break stays put if the move would carry it past a neighbouring break.
    mutating func captionMoved(from oldStart: TimeInterval, to newStart: TimeInterval) {
        guard oldStart != newStart, let index = firstIndex(where: { $0.time == oldStart }) else { return }
        if index > 0, newStart <= self[index - 1].time { return }
        if index + 1 < count, newStart >= self[index + 1].time { return }
        self[index].time = newStart
    }

    /// Whether break `id` can begin at `time` instead: it has to stay between its neighbours.
    func canMove(_ id: UUID, to time: TimeInterval) -> Bool {
        guard let index = firstIndex(where: { $0.id == id }), self[index].time != time else { return false }
        if index > 0, time <= self[index - 1].time { return false }
        if index + 1 < count, time >= self[index + 1].time { return false }
        return true
    }

    /// Moves break `id` to `time`, keeping its placement. False when it cannot go there.
    @discardableResult mutating func move(_ id: UUID, to time: TimeInterval) -> Bool {
        guard canMove(id, to: time), let index = firstIndex(where: { $0.id == id }) else { return false }
        self[index].time = time
        return true
    }

    /// The caption break `index` sits above in the list: the first one starting at or after it.
    func captionIndex(after index: Int, in captions: [Caption]) -> Int? {
        guard indices.contains(index) else { return nil }
        return captions.firstIndex { $0.start >= self[index].time }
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
