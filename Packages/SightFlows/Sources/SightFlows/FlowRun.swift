// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// Identifies one provider run as the store keeps it. The store mints it when the pipeline opens the run.
public struct FlowRunID: Sendable, Hashable {
    /// The store's number for the run.
    public let rawValue: Int64

    /// Wraps the store's number for a run.
    public init(rawValue: Int64) {
        self.rawValue = rawValue
    }
}

/// One provider run as the pipeline saw it: its source, when it started, how its stream's time maps to the store's,
/// and the provider's coverage table as it stood, from which a reader rebuilds `ConnectionCoverage`.
public struct FlowRun: Sendable, Hashable {
    /// The provider.
    public let source: ConnectionProviderID

    /// When the pipeline began reading it, in store time.
    public let started: Date

    /// Store time less stream time, in seconds.
    public let streamOffset: Double

    /// Whether the offset is settled: past the window in which the store's clock may still follow a correction.
    public let offsetSettled: Bool

    /// Whose processes it can see.
    public let scope: ProcessScope

    /// How well it knows each kind of fact.
    public let coverage: ConnectionCoverage

    /// Where it can get host names from.
    public let nameSources: Set<NameSource>

    /// Whether it can hold or stop a connection.
    public let canEnforce: Bool

    /// Makes a run, or refuses a time or an offset that is not a number.
    public init(
        source: ConnectionProviderID,
        started: Date,
        streamOffset: Double,
        offsetSettled: Bool,
        scope: ProcessScope,
        coverage: ConnectionCoverage,
        nameSources: Set<NameSource>,
        canEnforce: Bool
    ) throws(FlowValueRefusal) {
        try FlowTime.check(started)
        try FlowTime.check(interval: streamOffset)
        self.source = source
        self.started = started
        self.streamOffset = streamOffset
        self.offsetSettled = offsetSettled
        self.scope = scope
        self.coverage = coverage
        self.nameSources = nameSources
        self.canEnforce = canEnforce
    }

    /// A run of the provider that reports `capabilities`.
    public init(
        capabilities: ProviderCapabilities,
        started: Date,
        streamOffset: Double,
        offsetSettled: Bool
    ) throws(FlowValueRefusal) {
        try self.init(
            source: capabilities.provider,
            started: started,
            streamOffset: streamOffset,
            offsetSettled: offsetSettled,
            scope: capabilities.scope,
            coverage: capabilities.coverage,
            nameSources: capabilities.nameSources,
            canEnforce: capabilities.canEnforce
        )
    }
}

/// How far the store has a run: the latest stream moment committed, the provider's latest completed look, and the
/// run's end once it has one.
public struct FlowRunProgress: Sendable, Hashable {
    /// The run.
    public let run: FlowRunID

    /// The latest stream moment committed, in store time.
    public let readThrough: Date

    /// The moment of the provider's latest completed look, in store time, or `nil` for a provider with exact times or
    /// before its first look. The pipeline takes it from the provider's stream (`ConnectionEvent.lookedAt`), so it is
    /// never ahead of the events taken; but it is ahead of `readThrough` while a connection of an earlier look is still
    /// held. So a reader takes an open, sighted connection's last sighting from it capped at `readThrough`.
    public let latestLook: Date?

    /// When the run ended, or `nil` while it goes on. The store puts it no earlier than the last moment it has stored
    /// under the run, which after a crash can be later than `readThrough`.
    public let ended: Date?

    /// Makes the progress of `flowRun`, or refuses a time before the run started or one that is not a number.
    public init(
        run: FlowRunID,
        of flowRun: FlowRun,
        readThrough: Date,
        latestLook: Date?,
        ended: Date?
    ) throws(FlowValueRefusal) {
        let times = [readThrough] + [latestLook, ended].compactMap(\.self)
        for time in times {
            try FlowTime.check(time)
        }
        try Self.check(times, started: flowRun.started)
        self.run = run
        self.readThrough = readThrough
        self.latestLook = latestLook
        self.ended = ended
    }

    private static func check(_ times: [Date], started: Date) throws(FlowValueRefusal) {
        guard times.allSatisfy({ $0 >= started }) else { throw .beforeRunStarted }
    }
}
