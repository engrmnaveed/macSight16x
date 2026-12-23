// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Where a flow goes, as matching reads it: the names given for it, the remote end and the direction.
///
/// Each name is sorted at once into bound or claimed by its source (`NameBinding`), and by whether the flow's server
/// name is another one, so no caller can make a name the program supplied count as bound. It takes whatever a provider
/// hands over, however many names that is, and keeps as many as a flow can have. Text that breaks matching's rules is
/// dropped and counted with the names left out. What matching compares is read once, here, so that comparing allocates
/// nothing.
public struct FlowDestination: Sendable, Equatable, Codable {
    /// The most names kept from one source; the rest are left out and counted. Only a name that can match takes a
    /// place: observed text that is no name is left out and counted before the cap.
    ///
    /// The system gives a flow one name of its own, and a TLS handshake names one server, so one is kept from each. An
    /// address may have answered for many names. How long a decision may take rests on these numbers (policy-engine
    /// §8.6).
    public static func mostNames(from source: NameSource) -> Int {
        switch source {
        case .dnsAnswer: 16
        case .flow, .tlsClientHello: 1
        }
    }

    /// The names given for the destination that can match, up to `mostNames(from:)` from each source, in the order
    /// they were given. Untrusted.
    public let names: [ObservedHostName]

    /// How many names were left out: text that is no name, and names past `mostNames(from:)`. It is there to be shown,
    /// and alone changes no verdict. A Never entry on a name stops only a program that gives that name.
    public let namesLeftOut: Int

    /// How many of those left out were a second name of the flow's own or of the handshake's, each other than the one
    /// kept. No provider gives any, so one that does is worth showing.
    ///
    /// Nobody can say which of two names the flow goes by, so with any left out none counts as tied to the address, and
    /// no name lets the flow through (`contradictedNames`): never more than with the first name alone. **What is said
    /// of the second name alone is not met:** a Never entry, a rule, an Always ask entry, and that the name is new or
    /// not recognized. Of 41,661 random flows given a second name, the review found 614 that would have had a stricter
    /// answer if every name were read, and none that a name let through (policy-engine §8.6).
    public let secondNamesLeftOut: Int

    /// The other end of the flow.
    public let remote: Observed<Endpoint>

    /// Which side opened the flow.
    public let direction: Observed<Direction>

    /// The names tied to the address that pass matching's rules, but for `contradictedNames`.
    let boundNames: [HostName]

    /// The names the program supplied that pass matching's rules, and `contradictedNames` last: they only tighten.
    let claimedNames: [HostName]

    /// The names that would be tied to the address if the flow's server name were not another one
    /// (`docs/decisions.md` #61 c), or if the flow had not been given a second name (`secondNamesLeftOut`). One address
    /// may serve many names, and the server name says which is asked for, so on this flow the others let nothing
    /// through. They still count wherever they make an answer stricter.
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

    /// Makes a destination, keeping up to `mostNames(from:)` names from each source and counting the rest. Where one is
    /// kept, the same name again is no second name and is not counted.
    public init(names: [ObservedHostName], remote: Observed<Endpoint>, direction: Observed<Direction>) {
        var kept: [ObservedHostName] = []
        var leftOut = LeftOut()
        for name in names {
            guard let host = HostName(name.name) else {
                leftOut.names += 1
                continue
            }
            let most = Self.mostNames(from: name.source)
            let given = kept.filter { $0.source == name.source }
            if given.count < most {
                kept.append(name)
            } else if most > 1 {
                leftOut.names += 1
            } else if given.first.flatMap({ HostName($0.name) }) != host {
                leftOut.names += 1
                leftOut.seconds += 1
            }
        }
        self.init(kept: kept, leftOut: leftOut, remote: remote, direction: direction)
    }

    /// The names left out: how many, and how many of them were a second name from a source that gives one.
    private struct LeftOut {
        var names = 0
        var seconds = 0
    }

    private init(
        kept: [ObservedHostName],
        leftOut: LeftOut,
        remote: Observed<Endpoint>,
        direction: Observed<Direction>
    ) {
        names = kept
        namesLeftOut = leftOut.names
        secondNamesLeftOut = leftOut.seconds
        self.remote = remote
        self.direction = direction
        func read(where test: (NameSource) -> Bool) -> [HostName] {
            kept.filter { test($0.source) }.compactMap { HostName($0.name) }
        }
        let serverNames = read { $0 == .tlsClientHello }
        let tied = read { NameBinding($0) == .bound }
        func isContradicted(_ name: HostName) -> Bool {
            leftOut.seconds > 0 || serverNames.contains { $0 != name }
        }
        boundNames = tied.filter { !isContradicted($0) }
        contradictedNames = tied.filter(isContradicted)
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
            && lhs.namesLeftOut == rhs.namesLeftOut && lhs.secondNamesLeftOut == rhs.secondNamesLeftOut
            && lhs.remote == rhs.remote && lhs.direction == rhs.direction
    }

    private enum CodingKeys: String, CodingKey {
        case names
        case namesLeftOut
        case secondNamesLeftOut
        case remote
        case direction
    }

    /// Decodes a destination and sorts its names again. Names past the cap are left out and added to the counts.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let read = try FlowDestination(
            names: container.decode([ObservedHostName].self, forKey: .names),
            remote: container.decode(Observed<Endpoint>.self, forKey: .remote),
            direction: container.decode(Observed<Direction>.self, forKey: .direction)
        )
        let names = try container.decode(Int.self, forKey: .namesLeftOut)
        let seconds = try container.decode(Int.self, forKey: .secondNamesLeftOut)
        guard names >= 0, 0 ... names ~= seconds else {
            throw DecodingError.dataCorruptedError(
                forKey: .namesLeftOut,
                in: container,
                debugDescription: "A count of names left out is not negative, and second names are among them."
            )
        }
        func total(_ counted: Int, _ recorded: Int) -> Int {
            let (sum, overflow) = counted.addingReportingOverflow(recorded)
            return overflow ? Int.max : sum
        }
        self.init(
            kept: read.names,
            leftOut: LeftOut(names: total(read.namesLeftOut, names), seconds: total(read.secondNamesLeftOut, seconds)),
            remote: read.remote,
            direction: read.direction
        )
    }

    /// Encodes the names, how many were left out, the remote end and the direction.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(names, forKey: .names)
        try container.encode(namesLeftOut, forKey: .namesLeftOut)
        try container.encode(secondNamesLeftOut, forKey: .secondNamesLeftOut)
        try container.encode(remote, forKey: .remote)
        try container.encode(direction, forKey: .direction)
    }
}
