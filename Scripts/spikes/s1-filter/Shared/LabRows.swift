// SPDX-License-Identifier: Apache-2.0

/// One flow to the lab's port, as the filter keeps it: the row a report lists (piece E2), and the two values that stay
/// in memory.
struct LabRow: Sendable {
    /// The flow's key, so that its reports find the row. In memory only: the report's row does not hold it.
    var key: FlowKey
    /// When the filter was asked about the flow, on `uptimeNanoseconds()`. In memory only: the report's times are
    /// counted from it.
    var startNs: UInt64
    /// The row as a report holds it.
    var report: LabFlowRow

    static let blank = LabRow(
        key: FlowKey(high: 0, low: 0), startNs: 0,
        report: LabFlowRow(
            family: .other, transport: .other, direction: .other, closed: false, bytesIn: 0, bytesOut: 0
        )
    )

    /// The time from the flow's start to `now`, zero if the clock reads less than at its start.
    func age(at now: UInt64) -> UInt64 {
        now >= startNs ? now - startNs : 0
    }
}

/// The flows to the lab's port (`PortClass.lab`), one row each, in the order they began, in a table of fixed size held
/// inline: a new flow writes one row, and a close or a statistics report finds its row among at most `capacity`, so
/// none of them allocates. A flow that finds the table full is counted and not kept. Reset with the other counts, so
/// that a scenario lists its own. These are the only flows whose byte counts the filter keeps one by one: the lab's own
/// transfers, whose sizes the lab tool chose.
///
/// Why: at a session on the test Mac the connecting side's byte counts were short by exactly one TCP transfer, and the
/// report could not say whether that flow's close came without counts or after the snapshot. A row says which: closed
/// with no bytes, or not closed yet; and the host's second snapshot, ten seconds after the first, says whether a close
/// came later. In a statistics mode (piece E3) a row also says how many reports came while the flow was open, when, and
/// what the last one gave, so that a close without counts can be set beside what was known just before it.
struct LabRows: Sendable {
    static let capacity = 32

    private var rows = InlineArray<32, LabRow>(repeating: LabRow.blank)
    /// The rows written since the last reset.
    private(set) var used = 0
    /// Flows to the lab's port that found the table full.
    private(set) var notKept: UInt64 = 0

    /// Writes a row for a new flow to the lab's port, begun at `began` on `uptimeNanoseconds()`; any other flow is not
    /// listed.
    mutating func add(_ flow: NewFlow, began: UInt64) {
        guard flow.port == .lab else {
            return
        }
        guard used < Self.capacity else {
            notKept &+= 1
            return
        }
        rows[used] = LabRow(
            key: flow.key, startNs: began,
            report: LabFlowRow(
                family: flow.family, transport: flow.transport, direction: flow.direction, closed: false, bytesIn: 0,
                bytesOut: 0
            )
        )
        used += 1
    }

    /// The row a report of a flow belongs to: the first of that key not closed yet, and failing that the first of that
    /// key.
    private func row(of key: FlowKey) -> Int? {
        var found: Int?
        for index in 0 ..< used where rows[index].key == key {
            if !rows[index].report.closed {
                return index
            }
            found = found ?? index
        }
        return found
    }

    /// Notes the close of a listed flow with the bytes its report gave, and when it came (`now`, on
    /// `uptimeNanoseconds()`). Answers whether a row was found.
    mutating func close(_ key: FlowKey, bytesIn: UInt64, bytesOut: UInt64, now: UInt64) -> Bool {
        guard let index = row(of: key) else {
            return false
        }
        rows[index].report.closed = true
        rows[index].report.closeNs = rows[index].age(at: now)
        rows[index].report.bytesIn = bytesIn
        rows[index].report.bytesOut = bytesOut
        return true
    }

    /// Notes a statistics report of a listed flow: its counts, which take the place of the last one's, and when it
    /// came. Answers whether a row was found.
    mutating func noteStatistics(_ key: FlowKey, bytesIn: UInt64, bytesOut: UInt64, now: UInt64) -> Bool {
        guard let index = row(of: key) else {
            return false
        }
        let age = rows[index].age(at: now)
        if rows[index].report.statistics == 0 {
            rows[index].report.firstStatisticsNs = age
        }
        rows[index].report.statistics &+= 1
        rows[index].report.statisticsBytesIn = bytesIn
        rows[index].report.statisticsBytesOut = bytesOut
        rows[index].report.lastStatisticsNs = age
        rows[index].report.statisticsAfterClose &+= rows[index].report.closed ? 1 : 0
        return true
    }

    /// Empties the table and its count of flows not kept.
    mutating func empty() {
        used = 0
        notKept = 0
    }

    /// The rows as a report holds them, in the order their flows began. Allocates; never called under the `state`
    /// lock.
    var report: [LabFlowRow] {
        (0 ..< used).map { rows[$0].report }
    }
}

/// One flow to the lab's port, in a report: what it was, whether its close was reported, and the bytes each way that
/// report gave (zero while it is not closed, and zero too when the close came without counts); and what its statistics
/// reports gave while it was open (piece E3). Every time is counted from the moment the filter was asked about the
/// flow.
struct LabFlowRow: ReportRecord {
    var family: Family
    var transport: Transport
    var direction: Direction
    var closed: Bool
    var bytesIn: UInt64
    var bytesOut: UInt64
    /// When the close came, zero while the flow is not closed.
    var closeNs: UInt64 = 0
    /// The flow's statistics reports, and the bytes each way the last of them gave.
    var statistics: UInt64 = 0
    var statisticsBytesIn: UInt64 = 0
    var statisticsBytesOut: UInt64 = 0
    /// When the first and the last of them came, zero when none did.
    var firstStatisticsNs: UInt64 = 0
    var lastStatisticsNs: UInt64 = 0
    /// Those of them that came after the close.
    var statisticsAfterClose: UInt64 = 0
}
