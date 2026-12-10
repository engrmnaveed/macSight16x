// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What a connection provider can and cannot tell, as data.
///
/// Screens, help pages and the README read this, so they cannot disagree about what Sight sees.
public struct ProviderCapabilities: Sendable, Codable, Equatable {
    /// The provider this describes.
    public var provider: ConnectionProviderID

    /// Whose processes it can see.
    public var scope: ProcessScope

    /// How many processes in its scope the system would not let it read at its latest look. Their connections
    /// are missing from the stream, so the interface says "Could not be read" with this count. Zero for a
    /// provider the system tells about every connection.
    public var unreadableProcesses: Int

    /// How well it knows each kind of fact, for the processes in its scope.
    public var coverage: ConnectionCoverage

    /// Where it can get host names from. Empty when it has no names: it then sees no DNS either.
    public var nameSources: Set<NameSource>

    /// The time between two looks, or `nil` when the system tells it about every connection as it happens.
    public var interval: Duration?

    /// Whether it can hold or stop a connection.
    public var canEnforce: Bool

    /// What the person has to approve before it can run. Empty when it needs nothing.
    public var needsFromPerson: [ProviderRequirement]

    /// Makes a report. Every field is asked for: a capability is never assumed.
    public init(
        provider: ConnectionProviderID,
        scope: ProcessScope,
        unreadableProcesses: Int,
        coverage: ConnectionCoverage,
        nameSources: Set<NameSource>,
        interval: Duration?,
        canEnforce: Bool,
        needsFromPerson: [ProviderRequirement]
    ) {
        self.provider = provider
        self.scope = scope
        self.unreadableProcesses = unreadableProcesses
        self.coverage = coverage
        self.nameSources = nameSources
        self.interval = interval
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
