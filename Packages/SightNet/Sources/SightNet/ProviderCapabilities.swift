// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What a connection provider can and cannot tell, as data.
///
/// Screens, help pages and the README read this, so they cannot disagree about what Sight sees.
public struct ProviderCapabilities: Sendable, Codable, Equatable {
    /// The provider this describes.
    public var provider: ConnectionProviderID

    /// Whose processes it can see.
    public var scope: ProcessScope

    /// How many processes it could not use at its latest look: those of its scope it tried to read and was refused,
    /// those whose owner could not be read, and those that have left its scope while they hold connections it reported.
    /// A process that exited before it could be read is not counted. A process counts as refused when any read of its
    /// sockets was refused or is not supported, even if others were read; one read only up to a cap does not. The
    /// interface says "Could not be read" with this count.
    ///
    /// Not known before the first look (`notReported`), and never for a provider that reads no process
    /// (`notCovered`). New connections of such a process are missing from the stream. One it already reported stays
    /// open, its facts ageing: the provider claims no close it did not see, and ends it, not exactly, at the look
    /// that finds it or its process gone.
    public var unreadableProcesses: Observed<UInt32>

    /// How many open connections wait over the limit, not reported. Not known until it has counted (`notReported`).
    ///
    /// Over the limit, a record waits. While a stream holds `ProviderStream.openRecordLimit` open records, a record
    /// that would be new is not reported. It is reported later, as `appeared`, if it is still open when one that was
    /// reported has ended: for a provider that looks at intervals, at the look after the one that reports the end,
    /// since a look admits only into the room left after the look before it; at once for one with exact times; oldest
    /// first by first sighting; stamped with the moment it is admitted, which is its `lastSeen`. A record that
    /// ended while it waited is never reported, open or ended. The count over the limit is how many are open and not
    /// reported at the latest look (now, for a provider with exact times): a present figure, not a running total.
    public var connectionsOverLimit: Observed<UInt32>

    /// How well it knows each kind of fact, for the processes in its scope.
    public var coverage: ConnectionCoverage

    /// Where it can get host names from. Empty when it has no names: it then sees no DNS either.
    public var nameSources: Set<NameSource>

    /// The time between two looks, or `nil` when the system tells it about every connection as it happens.
    public var interval: Duration?

    /// For a provider that looks at intervals, the moment of its latest completed look, one that stopped at a cap
    /// included (such a look says every connection it could not read is no longer sighted, and the gap after it starts
    /// at its own moment). A round of a fork watch is not a look and never moves it, and neither does a look that
    /// failed. Not known before the first completed look (`notReported`). `notCovered` for a provider with exact times,
    /// and only for one: a provider with an interval never reports it not covered.
    ///
    /// A reader of a stream takes the latest look from its own stream (`ConnectionEvent.lookedAt`), never from here:
    /// the moment here can be ahead of the events that reader has taken by however far it lags, and it would credit a
    /// look to a connection that look had already ended. This value is for the status and for a caller with no stream.
    /// The provider puts a look's events, and its `lookedAt`, into every subscriber's buffer before it reports the
    /// look's moment here.
    public var latestLook: Observed<Date>

    /// Whether it can hold or stop a connection.
    public var canEnforce: Bool

    /// What the person has to approve before it can run. Empty when it needs nothing.
    public var needsFromPerson: [ProviderRequirement]

    /// Makes a report. Every field is asked for: a capability is never assumed.
    public init(
        provider: ConnectionProviderID,
        scope: ProcessScope,
        unreadableProcesses: Observed<UInt32>,
        connectionsOverLimit: Observed<UInt32>,
        coverage: ConnectionCoverage,
        nameSources: Set<NameSource>,
        interval: Duration?,
        latestLook: Observed<Date>,
        canEnforce: Bool,
        needsFromPerson: [ProviderRequirement]
    ) {
        self.provider = provider
        self.scope = scope
        self.unreadableProcesses = unreadableProcesses
        self.connectionsOverLimit = connectionsOverLimit
        self.coverage = coverage
        self.nameSources = nameSources
        self.interval = interval
        self.latestLook = latestLook
        self.canEnforce = canEnforce
        self.needsFromPerson = needsFromPerson
    }

    /// How well this provider knows one kind of fact.
    public func coverage(of fact: ConnectionFact) -> Coverage {
        coverage[fact]
    }
}

public extension ProviderCapabilities {
    /// The facts where a record claims more, or something other, than this table allows.
    ///
    /// Pass the capabilities of the provider that made the record. A record contradicts the table when it
    /// has a value for a fact the provider cannot know, when it gives the wrong reason for not having one,
    /// when it calls a start or an end exact and the provider is not, or when its host name comes from a
    /// source the provider does not have. Empty means the record is as honest as the table.
    func contradictions(in connection: ObservedConnection) -> Set<ConnectionFact> {
        var found: Set<ConnectionFact> = []
        if !coverage.process.allows(connection.process) {
            found.insert(.process)
        }
        if !coverage.remoteAddress.allows(connection.remote) {
            found.insert(.remoteAddress)
        }
        if !coverage.direction.allows(connection.direction) {
            found.insert(.direction)
        }
        if !coverage.bytes.allows(connection.bytes) {
            found.insert(.bytes)
        }
        if !coverage.hostName.allows(connection.hostName) {
            found.insert(.hostName)
        }
        if case let .known(hostName) = connection.hostName, !nameSources.contains(hostName.source) {
            found.insert(.hostName)
        }
        let claimsExactTime = connection.firstSeenIsStart || connection.end?.isExact == true
        if claimsExactTime, coverage.startAndEnd != .exact {
            found.insert(.startAndEnd)
        }
        return found
    }
}
