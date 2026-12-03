// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One connection as a provider saw it.
///
/// A fact the provider may not have is `Observed`: known, or unknown with a reason. Nothing here is a guess
/// or a default, so the initializer asks for every field.
public struct ObservedConnection: Sendable, Codable, Equatable {
    /// Identifies the connection across the events that report it.
    public var id: ConnectionID

    /// The provider that reported it. Read the other fields against that provider's capabilities.
    public var source: ConnectionProviderID

    /// The process that opened or accepted it.
    public var process: Observed<ProcessKey>

    /// The protocol it runs over.
    public var transport: Transport

    /// The end on this Mac.
    public var local: Observed<Endpoint>

    /// The other end.
    public var remote: Observed<Endpoint>

    /// Which side opened it. Read the provider's coverage: a sampling provider infers this.
    public var direction: Observed<Direction>

    /// The name of the other end, and where the name came from.
    public var hostName: Observed<ObservedHostName>

    /// How much it has carried so far.
    public var bytes: Observed<ByteCounts>

    /// When the provider first saw it.
    public var firstSeen: Date

    /// Whether `firstSeen` is the moment the connection started. False when sampled: it had already started.
    public var firstSeenIsStart: Bool

    /// When the provider last saw it open.
    public var lastSeen: Date

    /// How the provider learned it was over, or `nil` while it is open as far as the provider knows.
    public var end: ConnectionEnd?

    /// Makes a record from everything the provider knows and does not know.
    public init(
        id: ConnectionID,
        source: ConnectionProviderID,
        process: Observed<ProcessKey>,
        transport: Transport,
        local: Observed<Endpoint>,
        remote: Observed<Endpoint>,
        direction: Observed<Direction>,
        hostName: Observed<ObservedHostName>,
        bytes: Observed<ByteCounts>,
        firstSeen: Date,
        firstSeenIsStart: Bool,
        lastSeen: Date,
        end: ConnectionEnd?
    ) {
        self.id = id
        self.source = source
        self.process = process
        self.transport = transport
        self.local = local
        self.remote = remote
        self.direction = direction
        self.hostName = hostName
        self.bytes = bytes
        self.firstSeen = firstSeen
        self.firstSeenIsStart = firstSeenIsStart
        self.lastSeen = lastSeen
        self.end = end
    }
}
