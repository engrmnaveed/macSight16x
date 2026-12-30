// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightNet

/// What a provider is doing at one moment, as far as its capabilities do not say it.
public struct FlowSourceStatus: Sendable, Hashable {
    /// Whether it is looking, late, or switched off.
    public let state: CoverageState

    /// The processes that wait over the limit, not reported.
    public let processesOverLimit: FlowFact<UInt32>

    /// The latest span in which its watch on short-lived programs was at its limit, on its stream's clock, or `nil` for
    /// a provider that never was, or that has no such watch. No event of its streams says so, since the looks went on.
    /// It keeps its start while it grows, and the pipeline stores it as a gap of the process stream.
    public let watchLimited: ObservationGap?

    /// The latest span in which its looks stopped at the most sockets one reads, on its stream's clock, or `nil` for a
    /// provider whose looks never did, or that has none. It is given and stored as `watchLimited` is. No event of its
    /// streams says so either: only the connections it could not see again say that they are no longer sighted.
    public let lookLimited: ObservationGap?

    /// Makes a status. Nothing has a default: a span left out would be stored as a time in which nothing was missed.
    public init(
        state: CoverageState,
        processesOverLimit: FlowFact<UInt32>,
        watchLimited: ObservationGap?,
        lookLimited: ObservationGap?
    ) {
        self.state = state
        self.processesOverLimit = processesOverLimit
        self.watchLimited = watchLimited
        self.lookLimited = lookLimited
    }
}

/// One connection provider, as the pipeline reads it.
public struct FlowSource: Sendable {
    /// Which provider it is. Its records name it, and the pipeline reads one provider of a kind.
    public let id: ConnectionProviderID

    let provider: any ConnectionProvider

    /// The provider's own time now: the clock its events are stamped from.
    let streamTime: @Sendable () -> Date

    let status: @Sendable () async -> FlowSourceStatus

    /// Makes a source. `streamTime` reads the clock the provider stamps its events from, which with the store's time
    /// gives the one difference between the two for a whole run.
    public init(
        id: ConnectionProviderID,
        provider: any ConnectionProvider,
        streamTime: @escaping @Sendable () -> Date,
        status: @escaping @Sendable () async -> FlowSourceStatus
    ) {
        self.id = id
        self.provider = provider
        self.streamTime = streamTime
        self.status = status
    }
}

/// The records of processes, as the session seam holds them: what a stored connection says of its program, beside the
/// seam's answer of who is behind it (`SessionSource.attribution(of:)`).
public protocol FlowProcessSource: Sendable {
    /// The latest records of a process and of those above it, itself first and then each one's parent, as far as they
    /// are held. Empty when the process's own is not.
    func records(along process: ProcessKey) async -> [ObservedProcess]
}

/// The session seam and the process records behind it, as the pipeline reads them.
public struct FlowSessionFeed: Sendable {
    /// The provider whose process stream the seam follows. Gaps in that stream are stored under it.
    public let id: ConnectionProviderID

    let sessions: any SessionSource
    let processes: any FlowProcessSource

    /// The process stream's own time now.
    let streamTime: @Sendable () -> Date

    /// Makes a feed.
    public init(
        id: ConnectionProviderID,
        sessions: any SessionSource,
        processes: any FlowProcessSource,
        streamTime: @escaping @Sendable () -> Date
    ) {
        self.id = id
        self.sessions = sessions
        self.processes = processes
        self.streamTime = streamTime
    }
}
