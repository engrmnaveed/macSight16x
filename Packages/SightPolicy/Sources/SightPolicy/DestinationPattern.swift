// SPDX-License-Identifier: Apache-2.0

/// One destination an entry stands for once categories, services and an agent's model provider are expanded: a
/// domain, a host, a block of addresses, or anywhere. What the compiler stores, and what one comparison tests.
public enum DestinationPattern: Sendable, Hashable, Codable {
    /// The name and every name under it, at a label boundary: `example.com` covers `api.example.com`.
    case domain(DomainName)
    /// The name only.
    case host(DomainName)
    /// Every address in the block.
    case range(AddressRange)
    /// Every destination.
    case anywhere

    /// What a match of this pattern with the destination rests on, or `nil` if they do not match for an entry of
    /// this effect. Port and direction are the entry's to check.
    ///
    /// A bound name or the address confirms a match. Only for an entry that tightens, a name the program supplied,
    /// or an IPv4 address read out of the well-known NAT64 prefix `64:ff9b::/96`, gives an unconfirmed one. Comparing
    /// allocates nothing.
    public func match(_ destination: FlowDestination, effect: EntryEffect) -> MatchBasis? {
        switch self {
        case let .domain(domain):
            if destination.boundNames.contains(where: { $0.isWithin(domain) }) {
                return .confirmed
            }
            guard effect == .tightens else { return nil }
            return destination.claimedNames.contains { $0.isWithin(domain) } ? .unconfirmed : nil
        case let .host(host):
            if destination.boundNames.contains(where: { $0.isExactly(host) }) {
                return .confirmed
            }
            guard effect == .tightens else { return nil }
            return destination.claimedNames.contains { $0.isExactly(host) } ? .unconfirmed : nil
        case let .range(range):
            if let address = destination.address, range.contains(address) {
                return .confirmed
            }
            guard effect == .tightens, let carried = destination.nat64Address else { return nil }
            return range.contains(carried) ? .unconfirmed : nil
        case .anywhere:
            return .confirmed
        }
    }
}
