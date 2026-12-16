// SPDX-License-Identifier: Apache-2.0

/// One flow to the lab's port, as the report lists it (piece E2): what it was, and what its close said.
struct LabRow: Sendable {
    /// The flow's key, so that its close finds the row. In memory only: the report's row does not hold it.
    var key: FlowKey
    var family: Family
    var transport: Transport
    var direction: Direction
    /// Whether the system has reported the flow's close, and the bytes each way its close report gave.
    var closed = false
    var bytesIn: UInt64 = 0
    var bytesOut: UInt64 = 0

    static let blank = LabRow(key: FlowKey(high: 0, low: 0), family: .other, transport: .other, direction: .other)

    /// The row as a report holds it, without the key.
    var report: LabFlowRow {
        LabFlowRow(
            family: family, transport: transport, direction: direction, closed: closed, bytesIn: bytesIn,
            bytesOut: bytesOut
        )
    }
}

/// The flows to the lab's port (`PortClass.lab`), one row each, in the order they began, in a table of fixed size held
/// inline: a new flow writes one row, and a close finds its row among at most `capacity`, so neither allocates. A flow
/// that finds the table full is counted and not kept. Reset with the other counts, so that a scenario lists its own.
///
/// Why: at a session on the test Mac the connecting side's byte counts were short by exactly one TCP transfer, and the
/// report could not say whether that flow's close came without counts or after the snapshot. A row says which: closed
/// with no bytes, or not closed yet; and the host's second snapshot, ten seconds after the first, says whether a close
/// came later.
struct LabRows: Sendable {
    static let capacity = 32

    private var rows = InlineArray<32, LabRow>(repeating: LabRow.blank)
    /// The rows written since the last reset.
    private(set) var used = 0
    /// Flows to the lab's port that found the table full.
    private(set) var notKept: UInt64 = 0

    /// Writes a row for a new flow to the lab's port; any other flow is not listed.
    mutating func add(_ flow: NewFlow) {
        guard flow.port == .lab else {
            return
        }
        guard used < Self.capacity else {
            notKept &+= 1
            return
        }
        rows[used] = LabRow(key: flow.key, family: flow.family, transport: flow.transport, direction: flow.direction)
        used += 1
    }

    /// Notes the close of a listed flow with the bytes its report gave: the first row of that key not closed yet, and
    /// failing that the first row of that key. Answers whether a row was found.
    mutating func close(_ key: FlowKey, bytesIn: UInt64, bytesOut: UInt64) -> Bool {
        var found: Int?
        for index in 0 ..< used where rows[index].key == key {
            if !rows[index].closed {
                found = index
                break
            }
            found = found ?? index
        }
        guard let found else {
            return false
        }
        rows[found].closed = true
        rows[found].bytesIn = bytesIn
        rows[found].bytesOut = bytesOut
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
/// report gave (zero while it is not closed).
struct LabFlowRow: ReportRecord {
    var family: Family
    var transport: Transport
    var direction: Direction
    var closed: Bool
    var bytesIn: UInt64
    var bytesOut: UInt64
}
