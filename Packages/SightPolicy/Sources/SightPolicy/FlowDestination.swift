// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Where a flow goes, as matching reads it: the names given for it, the remote end and the direction.
///
/// Each name is sorted at once into bound or claimed by its source (`NameBinding`), so no caller can make a name the
/// program supplied count as bound. Names that break matching's rules are kept for the record and match nothing.
/// What matching compares is read once, here, so that comparing allocates nothing.
public struct FlowDestination: Sendable, Equatable, Codable {
    /// The names given for the destination, at most one per source, in the order they were given. Untrusted.
    public let names: [ObservedHostName]

    /// The other end of the flow.
    public let remote: Observed<Endpoint>

    /// Which side opened the flow.
    public let direction: Observed<Direction>

    /// The names tied to the address that pass matching's rules.
    let boundNames: [ObservedName]

    /// The names the program supplied that pass matching's rules.
    let claimedNames: [ObservedName]

    /// The remote address, IPv4-mapped read as IPv4, if it is known.
    let address: PolicyAddress?

    /// The remote port, if it is known.
    let port: UInt16?

    /// Makes a destination. Of several names from one source only the first is kept.
    public init(names: [ObservedHostName], remote: Observed<Endpoint>, direction: Observed<Direction>) {
        var kept: [ObservedHostName] = []
        for name in names where !kept.contains(where: { $0.source == name.source }) {
            kept.append(name)
        }
        self.names = kept
        self.remote = remote
        self.direction = direction
        boundNames = kept.filter { NameBinding($0.source) == .bound }.compactMap { ObservedName($0.name) }
        claimedNames = kept.filter { NameBinding($0.source) == .claimed }.compactMap { ObservedName($0.name) }
        if case let .known(endpoint) = remote {
            address = PolicyAddress(endpoint.address)
            port = endpoint.port
        } else {
            address = nil
            port = nil
        }
    }

    /// Compares the names byte for byte, with their sources and whether they were cut, and the remote end and the
    /// direction.
    public static func == (lhs: FlowDestination, rhs: FlowDestination) -> Bool {
        lhs.names.count == rhs.names.count
            && zip(lhs.names, rhs.names).allSatisfy { left, right in
                left.source == right.source && left.name.isTruncated == right.name.isTruncated
                    && PolicyText.same(left.name.untrusted, right.name.untrusted)
            }
            && lhs.remote == rhs.remote && lhs.direction == rhs.direction
    }

    private enum CodingKeys: String, CodingKey {
        case names
        case remote
        case direction
    }

    /// Decodes a destination and sorts its names again.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            names: container.decode([ObservedHostName].self, forKey: .names),
            remote: container.decode(Observed<Endpoint>.self, forKey: .remote),
            direction: container.decode(Observed<Direction>.self, forKey: .direction)
        )
    }

    /// Encodes the names, the remote end and the direction.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(names, forKey: .names)
        try container.encode(remote, forKey: .remote)
        try container.encode(direction, forKey: .direction)
    }
}
