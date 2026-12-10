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

    /// What a match of this pattern with the destination rests on, or `nil` if they do not match. Port and direction
    /// are the entry's to check.
    ///
    /// A name pattern is tried against the bound names first, then against the claimed ones. Comparing allocates
    /// nothing.
    public func match(_ destination: FlowDestination) -> MatchBasis? {
        switch self {
        case let .domain(domain):
            if destination.boundNames.contains(where: { $0.isWithin(domain) }) {
                return .boundNameOrAddress
            }
            return destination.claimedNames.contains { $0.isWithin(domain) } ? .claimedName : nil
        case let .host(host):
            if destination.boundNames.contains(where: { $0.isExactly(host) }) {
                return .boundNameOrAddress
            }
            return destination.claimedNames.contains { $0.isExactly(host) } ? .claimedName : nil
        case let .range(range):
            guard let address = destination.address, range.contains(address) else { return nil }
            return .boundNameOrAddress
        case .anywhere:
            return .boundNameOrAddress
        }
    }
}
