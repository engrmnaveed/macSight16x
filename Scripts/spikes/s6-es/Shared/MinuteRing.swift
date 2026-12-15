// SPDX-License-Identifier: Apache-2.0

/// A number per event kind, held as fields so that a row allocates nothing.
struct KindCounts: ReportRecord {
    var processStart: UInt64 = 0
    var fork: UInt64 = 0
    var processEnd: UInt64 = 0
    var permissionChange: UInt64 = 0
    var startupItemAdded: UInt64 = 0
    var startupItemRemoved: UInt64 = 0
    var fileOpen: UInt64 = 0

    mutating func add(_ amount: UInt64, to kind: EventKind) {
        switch kind {
        case .processStart: processStart &+= amount
        case .fork: fork &+= amount
        case .processEnd: processEnd &+= amount
        case .permissionChange: permissionChange &+= amount
        case .startupItemAdded: startupItemAdded &+= amount
        case .startupItemRemoved: startupItemRemoved &+= amount
        case .fileOpen: fileOpen &+= amount
        }
    }
}

/// A number per client.
struct ClientCounts: ReportRecord {
    var processes: UInt64 = 0
    var files: UInt64 = 0

    mutating func add(_ amount: UInt64, to client: ClientRole) {
        switch client {
        case .processes: processes &+= amount
        case .files: files &+= amount
        }
    }
}

/// One minute, as the client keeps it while it runs: fixed fields only.
struct MinuteRow: Sendable, Equatable {
    /// Minutes since the client started.
    var minute: UInt64 = 0
    var events = KindCounts()
    /// Events lost, from the per-kind sequence numbers.
    var lost = KindCounts()
    /// Events lost, from the per-client sequence numbers.
    var lostByClient = ClientCounts()
    /// New clients started in this minute.
    var newStarts = ClientCounts()
    var handling = Log2Histogram()
    /// The client's own use at the minute's last sample, if one was taken.
    var cost = ClientCostRecord()
    var costSampled = false

    /// The row as a report holds it. Allocates; never called in the handler.
    var record: MinuteRecord {
        MinuteRecord(
            minute: minute,
            events: events,
            lost: lost,
            lostByClient: lostByClient,
            newStarts: newStarts,
            handling: handling.record,
            cost: cost,
            costSampled: costSampled
        )
    }
}

/// One minute, as a report holds it.
struct MinuteRecord: ReportRecord {
    var minute: UInt64 = 0
    var events = KindCounts()
    var lost = KindCounts()
    var lostByClient = ClientCounts()
    var newStarts = ClientCounts()
    var handling = HistogramRecord()
    var cost = ClientCostRecord()
    var costSampled = false
}

/// The last `capacity` minutes, one row each, in a ring made in full when the ring is: a new minute writes over the
/// oldest row once the ring is full, and that is counted. A minute with no event and no sample has no row; each row
/// carries its own minute. The minute is handed in, worked out by the client from its own clock.
struct MinuteRing: Sendable {
    /// The spike's ring: a day of minutes.
    static let standardCapacity = 1440

    let capacity: Int
    private var rows: [MinuteRow]
    /// Where the newest row is, and how many rows are held.
    private var newest = 0
    private(set) var held = 0
    private(set) var overwritten: UInt64 = 0
    /// Times a minute earlier than the newest row's was handed in. Its counts go to the newest row.
    private(set) var clockBackwards: UInt64 = 0

    init(capacity: Int = MinuteRing.standardCapacity) {
        self.capacity = max(1, capacity)
        rows = Array(repeating: MinuteRow(), count: self.capacity)
    }

    /// Changes the row of a minute, starting it if it is newer than the newest row.
    mutating func withRow<Result>(at minute: UInt64, _ body: (inout MinuteRow) -> Result) -> Result {
        if held == 0 {
            held = 1
            newest = 0
            rows[0] = MinuteRow(minute: minute)
        } else if minute > rows[newest].minute {
            newest = (newest + 1) % capacity
            if held == capacity {
                overwritten &+= 1
            } else {
                held += 1
            }
            rows[newest] = MinuteRow(minute: minute)
        } else if minute < rows[newest].minute {
            clockBackwards &+= 1
        }
        return body(&rows[newest])
    }

    /// The rows, oldest first. Allocates; never called in the handler.
    var records: [MinuteRecord] {
        (0 ..< held).map { offset in
            rows[(newest - held + 1 + offset + capacity) % capacity].record
        }
    }
}
