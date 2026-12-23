// SPDX-License-Identifier: Apache-2.0

/// One day's work of the retention, and how much of it is done. It is kept in memory from one call of the jobs to the
/// next. After a start it begins again, and finds little left of what was done before.
struct FlowRetentionDay {
    enum Step: Equatable {
        /// Clears where browsers' programs connected, found by the signatures that have been read since (§15.8).
        case browsers
        /// Saves the time ages are measured from.
        case reference
        case expire(FlowRetention.Expiring)
        case unnamed(FlowRetention.Unnamed)
        /// Sessions, actors and runs that nothing names, once a week.
        case unnamedWeekly
        /// Saves that the day's work is done.
        case done
    }

    /// Everything a day may hold, in its order: what names a row goes before the row. The browsers come before any of
    /// it: the more rows are still there, the more exactly can the rest be worked out without them.
    ///
    /// A cut for size, when there is one, comes after what goes by age and before what nothing names. It may take only
    /// what store.md §15.11 allows it.
    static let steps: [Step] = [.browsers, .reference] + FlowRetention.Expiring.allCases.map(Step.expire)
        + FlowRetention.Unnamed.allCases.map(Step.unnamed) + [.unnamedWeekly, .done]

    /// The UTC day, by its first second.
    let day: Int64

    private var left: ArraySlice<Step>

    /// The last row found that nothing names, of the kind that is being looked for.
    private(set) var after = FlowRetention.Key()

    /// The work of a day, after another day's was last done. The first day's holds everything.
    init(_ day: Int64, after last: Int64?) {
        self.day = day
        let isWeekly = last.map { Self.week(of: $0) != Self.week(of: day) } ?? true
        left = Self.steps.filter { isWeekly || $0 != .unnamedWeekly }[...]
    }

    /// The step to take next, or `nil` when the day is done.
    var step: Step? {
        left.first
    }

    /// Goes on to the next step.
    mutating func stepDone() {
        left.removeFirst()
        after = FlowRetention.Key()
    }

    /// Goes on with the same step, after a row.
    mutating func goOn(after key: FlowRetention.Key) {
        after = key
    }

    /// The UTC day a second is in, by its first second.
    static func day(of second: Double) -> Int64? {
        RollUpTier.hour.start(of: second).map { floorDivide($0, 86400) * 86400 }
    }

    private static func week(of day: Int64) -> Int64 {
        floorDivide(day, 7 * 86400)
    }
}
