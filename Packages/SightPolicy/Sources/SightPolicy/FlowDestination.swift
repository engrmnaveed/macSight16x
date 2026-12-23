// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Where a flow goes, as matching reads it: the names given for it, the remote end and the direction.
///
/// Each name is sorted at once into bound or claimed by its source (`NameBinding`), and by whether the flow's server
/// name is another one, so no caller can make a name the program supplied count as bound. Text that breaks matching's
/// rules is dropped and counted with the names left out. What matching compares is read once, here, so that comparing
/// allocates nothing.
public struct FlowDestination: Sendable, Equatable, Codable {
    /// The most names kept from one source. Past it, names are left out and counted. Only a name that can match
    /// takes a place: observed text that is no name is left out and counted before the cap.
    public static let namesPerSource = 16

    /// The names given for the destination that can match, up to `namesPerSource` from each source, in the order
    /// they were given. Untrusted.
    public let names: [ObservedHostName]

    /// How many names were left out: text that is no name, and names past `namesPerSource`. It changes no verdict;
    /// it is there to be shown. A Never entry on a name stops only a program that gives that name.
    public let namesLeftOut: Int

    /// The other end of the flow.
    public let remote: Observed<Endpoint>

    /// Which side opened the flow.
    public let direction: Observed<Direction>

    /// The names tied to the address that pass matching's rules, but for `contradictedNames`.
    let boundNames: [HostName]

    /// The names the program supplied that pass matching's rules, and after them `contradictedNames`: they only tighten.
    let claimedNames: [HostName]

    /// The names that would be tied to the address if the flow's server name were not another one
    /// (`docs/decisions.md` #61 c). One address may serve many names, and the server name says which is asked for, so
    /// on this flow the others let nothing through. They still count wherever they make an answer stricter.
    ///
    /// A server name counts only if it is a name: text that is none contradicts nothing, as a flow with no server name
    /// has nothing to contradict its own.
    let contradictedNames: [HostName]

    /// The remote address, IPv4-mapped read as IPv4, if it is known.
    let address: PolicyAddress?

    /// The IPv4 address the remote address carries, if it is in the well-known NAT64 prefix `64:ff9b::/96`.
    let nat64Address: PolicyAddress?

    /// The remote port, if it is known.
    let port: UInt16?

    /// Makes a destination, keeping up to `namesPerSource` names from each source and counting the rest.
    public init(names: [ObservedHostName], remote: Observed<Endpoint>, direction: Observed<Direction>) {
        var kept: [ObservedHostName] = []
        var leftOut = 0
        for name in names {
            if HostName(name.name) != nil, kept.count(where: { $0.source == name.source }) < Self.namesPerSource {
                kept.append(name)
            } else {
                leftOut += 1
            }
        }
        self.init(kept: kept, leftOut: leftOut, remote: remote, direction: direction)
    }

    private init(kept: [ObservedHostName], leftOut: Int, remote: Observed<Endpoint>, direction: Observed<Direction>) {
        names = kept
        namesLeftOut = leftOut
        self.remote = remote
        self.direction = direction
        func read(where test: (NameSource) -> Bool) -> [HostName] {
            kept.filter { test($0.source) }.compactMap { HostName($0.name) }
        }
        let serverNames = read { $0 == .tlsClientHello }
        let tied = read { NameBinding($0) == .bound }
        boundNames = tied.filter { name in serverNames.allSatisfy { $0 == name } }
        contradictedNames = tied.filter { name in serverNames.contains { $0 != name } }
        claimedNames = read { NameBinding($0) == .claimed } + contradictedNames
        if case let .known(endpoint) = remote {
            let read = PolicyAddress(endpoint.address)
            address = read
            nat64Address = read.nat64
            port = endpoint.port
        } else {
            address = nil
            nat64Address = nil
            port = nil
        }
    }

    /// Compares the names byte for byte, with their sources, how many were left out, and the remote end and the
    /// direction. Whether a name was cut is not compared: a cut name is no name, so no kept name is ever cut.
    public static func == (lhs: FlowDestination, rhs: FlowDestination) -> Bool {
        lhs.names.count == rhs.names.count
            && zip(lhs.names, rhs.names).allSatisfy { left, right in
                left.source == right.source && PolicyText.same(left.name.untrusted, right.name.untrusted)
            }
            && lhs.namesLeftOut == rhs.namesLeftOut && lhs.remote == rhs.remote && lhs.direction == rhs.direction
    }

    private enum CodingKeys: String, CodingKey {
        case names
        case namesLeftOut
        case remote
        case direction
    }

    /// Decodes a destination and sorts its names again. Names past the cap are left out and added to the count.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let read = try FlowDestination(
            names: container.decode([ObservedHostName].self, forKey: .names),
            remote: container.decode(Observed<Endpoint>.self, forKey: .remote),
            direction: container.decode(Observed<Direction>.self, forKey: .direction)
        )
        let recorded = try container.decode(Int.self, forKey: .namesLeftOut)
        guard recorded >= 0 else {
            throw DecodingError.dataCorruptedError(
                forKey: .namesLeftOut,
                in: container,
                debugDescription: "A count of names left out is not negative."
            )
        }
        let (total, overflow) = read.namesLeftOut.addingReportingOverflow(recorded)
        self.init(
            kept: read.names,
            leftOut: overflow ? Int.max : total,
            remote: read.remote,
            direction: read.direction
        )
    }

    /// Encodes the names, how many were left out, the remote end and the direction.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(names, forKey: .names)
        try container.encode(namesLeftOut, forKey: .namesLeftOut)
        try container.encode(remote, forKey: .remote)
        try container.encode(direction, forKey: .direction)
    }
}
