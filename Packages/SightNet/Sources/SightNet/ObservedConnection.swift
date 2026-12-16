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

    /// For a provider that looks at intervals, whether its looks still see the connection: true while they do, false
    /// once a look could not tell, every process known to hold its socket being one that look did not read whole.
    /// `nil` for a provider with exact times, which has no looks.
    ///
    /// Not sighted, the record keeps its last real sighting as `lastSeen`, which does not move until a look or a round
    /// sees the connection again or a look finds it gone. Sighted and open, its last sighting is the later of its
    /// `lastSeen` and the latest look the reader has been told of in its stream (`ConnectionEvent.lookedAt`), since a
    /// sighting alone sends nothing and a round can see a connection after the latest look. A look whose socket list
    /// stopped at a cap reads that process as not read whole, even if the part it read held the socket: the connection
    /// is said not sighted, which claims less than was seen, never more.
    public var sighted: Bool?

    /// Makes a record from everything the provider knows and does not know. `sighted` is left out only by a provider
    /// with exact times.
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
        end: ConnectionEnd?,
        sighted: Bool? = nil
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
        self.sighted = sighted
    }
}

/// The coding of a record: every fact is a required key, `end` is left out while the connection is open, and
/// `sighted` is required and may be null, so a record that never said whether it was sighted does not decode.
public extension ObservedConnection {
    private enum CodingKeys: String, CodingKey {
        case id, source, process, transport, local, remote, direction, hostName, bytes, firstSeen, firstSeenIsStart
        case lastSeen, end, sighted
    }

    /// Decodes a record that names every fact, `sighted` included, null for a provider with exact times.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(ConnectionID.self, forKey: .id)
        source = try container.decode(ConnectionProviderID.self, forKey: .source)
        process = try container.decode(Observed<ProcessKey>.self, forKey: .process)
        transport = try container.decode(Transport.self, forKey: .transport)
        local = try container.decode(Observed<Endpoint>.self, forKey: .local)
        remote = try container.decode(Observed<Endpoint>.self, forKey: .remote)
        direction = try container.decode(Observed<Direction>.self, forKey: .direction)
        hostName = try container.decode(Observed<ObservedHostName>.self, forKey: .hostName)
        bytes = try container.decode(Observed<ByteCounts>.self, forKey: .bytes)
        firstSeen = try container.decode(Date.self, forKey: .firstSeen)
        firstSeenIsStart = try container.decode(Bool.self, forKey: .firstSeenIsStart)
        lastSeen = try container.decode(Date.self, forKey: .lastSeen)
        end = try container.decodeIfPresent(ConnectionEnd.self, forKey: .end)
        // Required, null allowed: `decode` of an optional refuses a missing key and reads null as `nil`.
        sighted = try container.decode(Bool?.self, forKey: .sighted)
    }

    /// Encodes every fact, `sighted` as null when the provider has exact times.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(source, forKey: .source)
        try container.encode(process, forKey: .process)
        try container.encode(transport, forKey: .transport)
        try container.encode(local, forKey: .local)
        try container.encode(remote, forKey: .remote)
        try container.encode(direction, forKey: .direction)
        try container.encode(hostName, forKey: .hostName)
        try container.encode(bytes, forKey: .bytes)
        try container.encode(firstSeen, forKey: .firstSeen)
        try container.encode(firstSeenIsStart, forKey: .firstSeenIsStart)
        try container.encode(lastSeen, forKey: .lastSeen)
        try container.encodeIfPresent(end, forKey: .end)
        if let sighted {
            try container.encode(sighted, forKey: .sighted)
        } else {
            try container.encodeNil(forKey: .sighted)
        }
    }
}
