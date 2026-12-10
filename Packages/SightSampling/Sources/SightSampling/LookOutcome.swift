// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// What one look produced: the events of each stream, whether the look completed, its counts, and the processes the
/// table let go of.
public struct LookOutcome: Sendable, Equatable {
    /// The look's process events: the provider's own gap before it, if any, then every event of the look, ancestors
    /// first, all stamped with the look's one moment.
    public var processEvents: [ProcessEvent]

    /// The look's connection events: the gap, then the ends, then the connections reported for the first time.
    public var connectionEvents: [ConnectionEvent]

    /// Whether the look sent its events. A look whose process list failed did not; its span is part of the gap the
    /// next completed look sends.
    public var isCompleted: Bool

    /// The look's counts, or `nil` for a look that did not complete.
    public var counts: LookCounts?

    /// The processes the provider's table let go of in this look: nothing asks about them any more, so their owner
    /// forgets them (`AttributionMemory.forget`).
    public var released: [ProcessKey]

    /// Makes the outcome of one look.
    public init(
        processEvents: [ProcessEvent],
        connectionEvents: [ConnectionEvent],
        isCompleted: Bool,
        counts: LookCounts?,
        released: [ProcessKey]
    ) {
        self.processEvents = processEvents
        self.connectionEvents = connectionEvents
        self.isCompleted = isCompleted
        self.counts = counts
        self.released = released
    }
}

extension LookOutcome {
    /// The outcome of a look that did not complete: no events, no counts.
    static let notCompleted = LookOutcome(
        processEvents: [],
        connectionEvents: [],
        isCompleted: false,
        counts: nil,
        released: []
    )
}

/// What one completed look counted, each a present figure for that look, never a running total.
public struct LookCounts: Sendable, Hashable {
    /// The person's processes whose sockets the look tried to read and was refused, or found not supported, in whole
    /// or in part. Not a process that exited before it could be read.
    public var unreadableProcesses: UInt32

    /// Listed processes whose key could not be read (refused or not supported), so they could not be reported.
    public var unidentifiedProcesses: UInt32

    /// Listed processes read alive under a key the stream has already reported as exited, because an earlier reading
    /// said they were gone: never reported a second time.
    public var processesReadAfterExit: UInt32

    /// Open connections waiting over the open-record limit, not reported.
    public var connectionsOverLimit: UInt32

    /// Running processes waiting over the open-record limit, not reported.
    public var processesOverLimit: UInt32

    /// Whether the process list stopped at its cap.
    public var processListHitCap: Bool

    /// Whether some of the person's processes' sockets were not read whole because the look stopped at a cap.
    public var socketsHitCap: Bool

    /// Makes the counts of one look.
    public init(
        unreadableProcesses: UInt32,
        unidentifiedProcesses: UInt32,
        processesReadAfterExit: UInt32,
        connectionsOverLimit: UInt32,
        processesOverLimit: UInt32,
        processListHitCap: Bool,
        socketsHitCap: Bool
    ) {
        self.unreadableProcesses = unreadableProcesses
        self.unidentifiedProcesses = unidentifiedProcesses
        self.processesReadAfterExit = processesReadAfterExit
        self.connectionsOverLimit = connectionsOverLimit
        self.processesOverLimit = processesOverLimit
        self.processListHitCap = processListHitCap
        self.socketsHitCap = socketsHitCap
    }
}
