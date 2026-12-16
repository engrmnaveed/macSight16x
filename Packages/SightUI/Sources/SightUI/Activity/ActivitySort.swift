// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How the 4× table is sorted (B4; views.md §13.10): by one column, one way. The newest first by default. It is the
/// section's own view state while Activity is on screen, and never reaches the feed.
///
/// Every order compares what the row carries beside its words, never a number read back from them: the time; the
/// styled reading of the Actor column and of the destination, in the person's own order of text; an amount's bytes,
/// the not-known ones last whichever way it runs; and a verdict's strictness. Rows that tie are ordered by time, the
/// newest first, and then as the feed gave them.
public struct ActivitySort: Sendable, Hashable {
    /// A column the table sorts by. What happened is not one: it is a phrase, not a value.
    public enum Column: Sendable, Hashable, CaseIterable {
        case time
        case actor
        case destination
        case sent
        case received
        case verdict

        /// The way a column runs when first chosen: the newest, the largest and the strictest first; names from A.
        var startsAscending: Bool {
            switch self {
            case .actor, .destination: true
            case .time, .sent, .received, .verdict: false
            }
        }
    }

    /// The column sorted by.
    public var column: Column

    /// Whether it runs from the least to the most: the oldest, the smallest, the least strict first, names from A.
    public var isAscending: Bool

    /// Makes an order.
    public init(column: Column, isAscending: Bool) {
        self.column = column
        self.isAscending = isAscending
    }

    /// The newest first, the table's order until a header is chosen.
    public static let newestFirst = ActivitySort(column: .time, isAscending: false)

    /// The order the table is drawn in while it shows or hides Sent and Received (`ActivityLayout.showsAmounts`): this
    /// one, but the newest first while it is by a column that is not shown. The choice itself is kept, so it returns
    /// with the columns.
    public func inForce(showsAmounts: Bool) -> ActivitySort {
        guard !showsAmounts, column == .sent || column == .received else { return self }
        return .newestFirst
    }

    /// The order after a column's header is chosen: the other way on the same column, or the new column its own way.
    public func choosing(_ column: Column) -> ActivitySort {
        column == self.column
            ? ActivitySort(column: column, isAscending: !isAscending)
            : ActivitySort(column: column, isAscending: column.startsAscending)
    }

    /// The rows in this order. `rows` come newest first, as the feed gives them, which settles any tie left.
    public func sorted(_ rows: [ActivityTableRow]) -> [ActivityTableRow] {
        rows.enumerated().sorted { first, second in
            if let order = compare(first.element, second.element) {
                return order
            }
            if first.element.time != second.element.time {
                return first.element.time > second.element.time
            }
            return first.offset < second.offset
        }.map(\.element)
    }

    /// Whether `first` comes before `second` in this column's order, or `nil` when they tie on it.
    private func compare(_ first: ActivityTableRow, _ second: ActivityTableRow) -> Bool? {
        switch column {
        case .time:
            return first.time == second.time ? nil : (first.time < second.time) == isAscending
        case .actor:
            return ordered(first.who.order, second.who.order)
        case .destination:
            return ordered(first.destination.order, second.destination.order)
                ?? ordered(first.destinationDetail?.order ?? "", second.destinationDetail?.order ?? "")
        case .sent:
            return ordered(first.sent.bytes, second.sent.bytes)
        case .received:
            return ordered(first.received.bytes, second.received.bytes)
        case .verdict:
            let (one, two) = (first.verdict.strictness, second.verdict.strictness)
            return one == two ? nil : (one < two) == isAscending
        }
    }

    /// Two texts in the person's own order of text, the way this order runs.
    private func ordered(_ first: String, _ second: String) -> Bool? {
        switch first.localizedStandardCompare(second) {
        case .orderedSame: nil
        case .orderedAscending: isAscending
        case .orderedDescending: !isAscending
        }
    }

    /// Two amounts the way this order runs, an amount not known last in both directions.
    private func ordered(_ first: UInt64?, _ second: UInt64?) -> Bool? {
        switch (first, second) {
        case (nil, nil): nil
        case (nil, _): false
        case (_, nil): true
        case let (one?, two?): one == two ? nil : (one < two) == isAscending
        }
    }
}
