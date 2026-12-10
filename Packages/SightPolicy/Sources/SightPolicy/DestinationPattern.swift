// SPDX-License-Identifier: Apache-2.0

import SightCore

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
    /// an IPv4 address read out of the well-known NAT64 prefix `64:ff9b::/96`, or a block when the remote address is
    /// not known, gives an unconfirmed one. Comparing allocates nothing.
    public func match(_ destination: FlowDestination, effect: EntryEffect) -> MatchBasis? {
        switch self {
        case let .domain(domain): Self.matchName(destination, effect: effect) { $0.isWithin(domain.host) }
        case let .host(host): Self.matchName(destination, effect: effect) { $0 == host.host }
        case let .range(range): Self.matchRange(range, destination, effect: effect)
        case .anywhere: .confirmed
        }
    }

    /// A bound name that `test` accepts confirms the match; for an entry that tightens, a claimed one gives an
    /// unconfirmed match.
    private static func matchName(
        _ destination: FlowDestination,
        effect: EntryEffect,
        _ test: (HostName) -> Bool
    ) -> MatchBasis? {
        if destination.boundNames.contains(where: test) {
            return .confirmed
        }
        guard effect == .tightens else { return nil }
        return destination.claimedNames.contains(where: test) ? .unconfirmed : nil
    }

    /// The remote address in the block confirms the match. For an entry that tightens, an address that is not known,
    /// which is treated as a port that is not known, or the IPv4 address a NAT64 address carries, in the block, gives
    /// an unconfirmed match.
    private static func matchRange(
        _ range: AddressRange,
        _ destination: FlowDestination,
        effect: EntryEffect
    ) -> MatchBasis? {
        guard let address = destination.address else {
            return effect == .tightens ? .unconfirmed : nil
        }
        if range.contains(address) {
            return .confirmed
        }
        guard effect == .tightens, let carried = destination.nat64Address else { return nil }
        return range.contains(carried) ? .unconfirmed : nil
    }
}
