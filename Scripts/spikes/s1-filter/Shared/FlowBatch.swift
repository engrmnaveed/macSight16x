// SPDX-License-Identifier: Apache-2.0

/// What the hot path hands the background identifier about one flow: small values only.
struct FlowRecord: Sendable, Equatable {
    var app: TokenFacts?
    var process: TokenFacts?
    var start: ProcessStart?
    var direction: Direction
    var transport: Transport
    var port: PortClass
    var hostname: HostnameShape
    var address: AddressClass
    /// The class the flow-time identifier gave the app token's process, or `nil` if it gave none: the background
    /// pass identifies only what this leaves out.
    var appClass: PathClass?
    /// The same for the process token's process, when it named another pid.
    var processClass: PathClass?

    static let blank = FlowRecord(
        app: nil, process: nil, start: nil, direction: .other, transport: .other, port: .none, hostname: .absent,
        address: .noEndpoint, appClass: nil, processClass: nil
    )
}

/// A batch of flow records of fixed capacity, filled by the hot path and taken whole by the identifier.
///
/// Every slot is made when the batch is, so adding a record writes into one and allocates nothing. A full batch takes
/// no more: the caller counts the flow instead. The identifier swaps a whole batch for an empty one under the lock,
/// which moves two references and copies no record.
struct FlowBatch: Sendable {
    private var records: [FlowRecord]
    /// The records added since the batch was last emptied.
    private(set) var filled = 0

    /// A batch of `capacity` records. The filter's two hold 16,384 each.
    init(capacity: Int = 16384) {
        records = Array(repeating: .blank, count: max(1, capacity))
    }

    var capacity: Int {
        records.count
    }

    /// Adds a record, or answers `false` when the batch is full.
    mutating func add(_ record: FlowRecord) -> Bool {
        guard filled < records.count else {
            return false
        }
        records[filled] = record
        filled += 1
        return true
    }

    /// The records added, oldest first.
    var added: ArraySlice<FlowRecord> {
        records[0 ..< filled]
    }

    /// Empties the batch, keeping its slots.
    mutating func empty() {
        filled = 0
    }
}
