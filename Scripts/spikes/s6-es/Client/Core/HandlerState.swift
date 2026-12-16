// SPDX-License-Identifier: Apache-2.0

import Synchronization
#if SWIFT_PACKAGE
    @testable import S6Shared
#endif

/// The client's own counts beside `SpikeState`: fixed fields only, made in full at start.
struct RunCounts: Sendable {
    var homeCandidatesRefused: UInt64 = 0
    var homeTargetsAdded: UInt64 = 0
    var notNotify: UInt64 = 0
    var notOnList: UInt64 = 0
    var otherClientsKind: UInt64 = 0
    var spansWithoutBytes: UInt64 = 0
    /// How long the lock was held while each report was made.
    var reportLockHeld = Log2Histogram()
    private var writes = Array(repeating: UInt64(0), count: ReportWriteOutcome.ordered.count)

    /// Counts a message that is not read: not a notification, not on the list, or the other client's.
    mutating func countApart(_ reading: HeaderReading) {
        switch reading {
        case .notNotify: notNotify &+= 1
        case .notOnList: notOnList &+= 1
        case .otherClientsKind: otherClientsKind &+= 1
        case .counted: break
        }
    }

    mutating func noteWrite(_ outcome: ReportWriteOutcome) {
        writes[outcome.position] &+= 1
    }

    func writes(_ outcome: ReportWriteOutcome) -> UInt64 {
        writes[outcome.position]
    }

    /// The counts as a report holds them, with only whether a home folder is known. Allocates.
    func record(homeKnown: Bool) -> RunRecord {
        RunRecord(
            homeFolder: homeKnown ? .known : .unknown,
            homeCandidatesRefused: homeCandidatesRefused,
            homeTargetsAdded: homeTargetsAdded,
            notNotify: notNotify,
            notOnList: notOnList,
            otherClientsKind: otherClientsKind,
            spansWithoutBytes: spansWithoutBytes,
            reportLockHeld: reportLockHeld.record,
            reportWrites: ReportWriteOutcome.ordered.map { WriteOutcomeCount(outcome: $0, count: writes($0)) }
        )
    }
}

/// Everything the handlers and the once-a-minute pass share: the spike's counts, the home folder once known, and the
/// client's own counts. Held only inside `SharedState`, under its one lock.
struct HandlerState: Sendable {
    var spike: SpikeState
    /// The test account's home folder, learned only from our lab tool's working folder (P2-1). Set once, never
    /// replaced, never written to a report: the report says only whether it is known.
    var home: HomeFolder?
    var run = RunCounts()

    init(capacities: Capacities) {
        spike = SpikeState(capacities: capacities)
    }
}

/// The one lock of the client (P2-3). Both clients' handlers and the once-a-minute pass take it, each for bounded work:
/// a handler for its counts, the pass to make the report. There is no other lock on the handlers' path, no actor and
/// nothing to wait for but this lock.
final class SharedState: Sendable {
    private let lock: Mutex<HandlerState>

    init(capacities: Capacities = .standard) {
        lock = Mutex(HandlerState(capacities: capacities))
    }

    /// Runs `body` on the state under the lock. `body` must do bounded work and no I/O, and must not keep the state:
    /// a copy of it would copy every table.
    func withLock<Result: Sendable>(_ body: (inout HandlerState) -> Result) -> Result {
        lock.withLock { state in
            body(&state)
        }
    }
}
