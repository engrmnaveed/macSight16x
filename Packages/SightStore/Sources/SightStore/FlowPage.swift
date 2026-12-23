// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows

/// Why a read of the stored connections gave nothing.
public enum FlowReadError: Error, Sendable, Hashable {
    /// The store has been closed.
    case unavailable
    /// The database could not be read.
    case readFailed
    /// Nothing that says where anything connected is given for now, since some of what is stored must still be cleared.
    /// Ask again later: the store goes on with it by itself.
    case clearing(FlowClearing)
}

/// Whose connections to read.
public enum FlowSelection: Sendable, Hashable {
    /// Every connection.
    case all
    /// The connections of one actor.
    case actor(ActorID)
    /// The connections of one session.
    case session(SessionID)
    /// The connections to one destination.
    case destination(DestinationKey)
}

/// Stored connections, as they stood at one moment.
public struct FlowPage: Sendable, Hashable {
    /// The connections, in the order the read says.
    public let records: [FlowRecord]

    /// The runs that reported them, as they stood at the same moment: a reader takes an open connection's last sighting
    /// from its run (`FlowRunRecord.lastSeen(of:)`).
    public let runs: [FlowRunID: FlowRunRecord]

    /// How many connections of the page could not be read, as when a later version wrote a code this one does not
    /// know. They are left out of `records`, and a reader says so rather than showing a page that looks whole.
    public let unreadable: Int

    /// Where a reader goes on from with `changes(after:limit:)`. For a page of changes, every change up to this
    /// revision is in it or in one before it; for any other page, the store's latest revision when it was read.
    public let revision: Int64

    /// Whether there was more than the read's limit.
    public let isCut: Bool
}

/// When Sight was looking, over a span of time: what a reader needs to tell a quiet time from one not observed.
public struct FlowObservation: Sendable, Hashable {
    /// The runs that were going on, oldest first.
    public let runs: [FlowRunRecord]

    /// The gaps that reach into the span. Nothing was observed inside one, on its stream, whether or not its reason is
    /// known.
    public let gaps: [FlowGapRecord]

    /// Each minute of each run, by run and then by minute. A minute with none was not observed.
    public let coverage: [CoverageReading]

    /// How many runs, gaps and minutes could not be read. While it is not zero, the span is not known whole.
    public let unreadable: Int

    /// How many stored runs and gaps were read though they hold a code this version does not know, as when a later
    /// version wrote them. Each is in `runs` or `gaps`, with no more said of it than is known.
    public let unrecognized: Int

    /// Whether everything seen before a time of the span is stored: each run that was looking then has ended, or was
    /// read up to that time. Until then a minute may still count too few. Only a resync adds to an earlier minute, and
    /// only inside its own gap.
    ///
    /// It is also true where no run was looking, as between a provider's start and its run reaching the store. Ask
    /// `runs` first whether there was one.
    public func isComplete(until time: Date) -> Bool {
        unreadable == 0 && runs.allSatisfy { $0.progress.ended != nil || $0.progress.readThrough >= time }
    }
}

/// Stored sessions, the latest first.
public struct FlowSessionPage: Sendable, Hashable {
    /// The sessions.
    public let sessions: [FlowSessionRecord]

    /// How many could not be read. They are left out of `sessions`.
    public let unreadable: Int

    /// Whether there was more than the read's limit.
    public let isCut: Bool
}
