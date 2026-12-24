// SPDX-License-Identifier: Apache-2.0

/// The order of the meter's rows and which of them are off (E2, BAR-4).
///
/// Every row always has one place in the order, on or off, so a row turned on again comes back to where it was. One
/// row at least is on: the menu bar item is the way into Sight, and an empty picture would leave nothing to click.
public struct MeterArrangement: Sendable, Hashable {
    /// Every row on, in the order of `MeterRow`.
    public static let standard = MeterArrangement()

    /// Every row, the ones that are off too, from the top.
    public private(set) var order: [MeterRow]

    /// The rows that are off.
    public private(set) var hidden: Set<MeterRow>

    /// Makes an arrangement from any order and any rows that are off. A row the order names twice keeps its first
    /// place, and one it does not name goes last, in the order of `MeterRow`. With every row off, all are on.
    public init(order: [MeterRow] = [], hidden: Set<MeterRow> = []) {
        var whole: [MeterRow] = []
        for row in order + MeterRow.allCases where !whole.contains(row) {
            whole.append(row)
        }
        self.order = whole
        self.hidden = hidden.count == MeterRow.allCases.count ? [] : hidden
    }

    /// The rows the meter shows, from the top.
    public var shown: [MeterRow] {
        order.filter { !hidden.contains($0) }
    }

    /// Whether the meter shows a row.
    public func isShown(_ row: MeterRow) -> Bool {
        !hidden.contains(row)
    }

    // MARK: On and off

    /// Whether a row can be turned on or off now: every row but the last one that is on.
    public func canChange(_ row: MeterRow) -> Bool {
        shown != [row]
    }

    /// Turns a row on or off. Turning off the last row that is on changes nothing.
    public mutating func setShown(_ isShown: Bool, for row: MeterRow) {
        if isShown {
            hidden.remove(row)
        } else if canChange(row) {
            hidden.insert(row)
        }
    }

    // MARK: Order

    /// One place up or down, for the keyboard and VoiceOver.
    public enum Step: Sendable, Hashable, CaseIterable {
        /// One place nearer the top.
        case higher
        /// One place nearer the bottom.
        case lower
    }

    /// Moves a row to a place in the whole order, counted from 0 at the top. A place past an end is that end.
    public mutating func move(_ row: MeterRow, to place: Int) {
        order.removeAll { $0 == row }
        order.insert(row, at: min(max(place, 0), order.count))
    }

    /// Whether a row has a place to go to in a direction.
    public func canMove(_ row: MeterRow, _ step: Step) -> Bool {
        switch step {
        case .higher: order.first != row
        case .lower: order.last != row
        }
    }

    /// Moves a row one place, if there is one.
    public mutating func move(_ row: MeterRow, _ step: Step) {
        guard canMove(row, step), let place = order.firstIndex(of: row) else { return }
        move(row, to: step == .higher ? place - 1 : place + 1)
    }
}
