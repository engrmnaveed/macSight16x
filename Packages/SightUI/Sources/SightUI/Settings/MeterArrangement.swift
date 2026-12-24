// SPDX-License-Identifier: Apache-2.0

/// The order of the meter's rows and which of them are off (E2, BAR-4).
///
/// Every row always has one place in the order, on or off, so a row turned on again comes back to where it was. A
/// person arranges the rows this build can light, which whoever makes the arrangement gives (`offered`). One of those
/// at least is on: the menu bar item is the way into Sight, and a meter that is always dark would leave nothing to
/// see it by. A row the build cannot light keeps its place, is drawn unlit, and is not listed.
public struct MeterArrangement: Sendable, Hashable {
    /// Every row on and listed, in the order of `MeterRow`.
    public static let standard = MeterArrangement()

    /// Every row, the ones that are off too, from the top.
    public private(set) var order: [MeterRow]

    /// The rows that are off.
    public private(set) var hidden: Set<MeterRow>

    /// The rows this build can light.
    public let offered: Set<MeterRow>

    /// Makes an arrangement from any order and any rows that are off. A row the order names twice keeps its first
    /// place, and one it does not name goes last, in the order of `MeterRow`. With every row that is offered off, all
    /// of those are on.
    public init(
        order: [MeterRow] = [],
        hidden: Set<MeterRow> = [],
        offering offered: Set<MeterRow> = Set(MeterRow.allCases)
    ) {
        var whole: [MeterRow] = []
        for row in order + MeterRow.allCases where !whole.contains(row) {
            whole.append(row)
        }
        self.order = whole
        self.hidden = offered.isSubset(of: hidden) ? hidden.subtracting(offered) : hidden
        self.offered = offered
    }

    /// The rows the meter shows, from the top.
    public var shown: [MeterRow] {
        order.filter(isShown)
    }

    /// Whether the meter shows a row.
    public func isShown(_ row: MeterRow) -> Bool {
        !hidden.contains(row)
    }

    /// The rows a person can arrange, the ones that are off too, from the top.
    public var listed: [MeterRow] {
        order.filter(isListed)
    }

    /// Whether a person can arrange a row: whether this build can light it.
    public func isListed(_ row: MeterRow) -> Bool {
        offered.contains(row)
    }

    // MARK: On and off

    /// Whether a row can be turned on or off now: every listed row but the last one that is on.
    public func canChange(_ row: MeterRow) -> Bool {
        isListed(row) && listed.filter(isShown) != [row]
    }

    /// Turns a row on or off. Turning off the last row that is on changes nothing.
    public mutating func setShown(_ isShown: Bool, for row: MeterRow) {
        guard canChange(row) else { return }
        if isShown {
            hidden.remove(row)
        } else {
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

    /// Moves a row to a place among the listed ones, counted from 0 at the top. A place past an end is that end. A row
    /// that is not listed stays where it is.
    public mutating func move(_ row: MeterRow, to place: Int) {
        var rows = listed
        guard let from = rows.firstIndex(of: row) else { return }
        rows.remove(at: from)
        rows.insert(row, at: min(max(place, 0), rows.count))
        var next = rows.makeIterator()
        order = order.map { isListed($0) ? next.next() ?? $0 : $0 }
    }

    /// Whether a row has a place to go to in a direction.
    public func canMove(_ row: MeterRow, _ step: Step) -> Bool {
        guard isListed(row) else { return false }
        return switch step {
        case .higher: listed.first != row
        case .lower: listed.last != row
        }
    }

    /// Moves a row one place, if there is one.
    public mutating func move(_ row: MeterRow, _ step: Step) {
        guard canMove(row, step), let place = listed.firstIndex(of: row) else { return }
        move(row, to: step == .higher ? place - 1 : place + 1)
    }
}
