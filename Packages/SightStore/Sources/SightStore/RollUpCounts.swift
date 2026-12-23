// SPDX-License-Identifier: Apache-2.0

/// What a roll-up row says of its connections. A sum of bytes is held at `Int64.max` rather than overflowing.
struct RollUpCounts: Equatable {
    var connections: Int64 = 0
    var exactStarts: Int64 = 0
    var ended: Int64 = 0

    /// How many of the connections' bytes are known, and how many are not.
    var bytesKnown: Int64 = 0
    var bytesUnknown: Int64 = 0

    /// The sums of the bytes that are known, or `nil` when none are.
    var bytesSent: Int64?
    var bytesReceived: Int64?

    /// The counts of no connection.
    init() {}

    /// Reads the counts a statement of the roll-ups gives, whose byte sums come in two halves.
    init(_ row: FlowRow) throws {
        connections = try row.value("connections")
        exactStarts = try row.value("exact_starts")
        ended = try row.value("ended")
        bytesKnown = try row.value("bytes_known")
        bytesUnknown = try row.value("bytes_unknown")
        bytesSent = try Self.sum(high: row.optional("sent_high"), low: row.optional("sent_low"))
        bytesReceived = try Self.sum(high: row.optional("received_high"), low: row.optional("received_low"))
    }

    /// Adds another row's connections.
    mutating func add(_ other: RollUpCounts) {
        connections += other.connections
        exactStarts += other.exactStarts
        ended += other.ended
        bytesKnown += other.bytesKnown
        bytesUnknown += other.bytesUnknown
        bytesSent = Self.sum(bytesSent, other.bytesSent)
        bytesReceived = Self.sum(bytesReceived, other.bytesReceived)
    }

    /// The columns of a row's counts.
    var columns: FlowColumns {
        [
            "connections": connections, "exact_starts": exactStarts, "ended": ended, "bytes_known": bytesKnown,
            "bytes_unknown": bytesUnknown, "bytes_sent": bytesSent, "bytes_received": bytesReceived,
        ]
    }

    private static func sum(_ first: Int64?, _ second: Int64?) -> Int64? {
        guard let first, let second else { return first ?? second }
        let total = first.addingReportingOverflow(second)
        return total.overflow ? .max : total.partialValue
    }

    /// A sum from the sums of its values' upper and lower 32 bits, or `nil` where nothing was added.
    static func sum(high: Int64?, low: Int64?) -> Int64? {
        guard let high, let low else { return nil }
        let upper = high.multipliedReportingOverflow(by: 1 << 32)
        return upper.overflow ? .max : sum(upper.partialValue, low)
    }
}
