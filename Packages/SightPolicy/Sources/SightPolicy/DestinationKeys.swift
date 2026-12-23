// SPDX-License-Identifier: Apache-2.0

import SightNet

/// What a table's entries can match one flow by, worked out once for all of them (policy-engine §3.1, §8.2).
///
/// Entries name a domain, a category or a service by its place in the string pool, so matching one is comparing
/// places.
struct DestinationKeys {
    /// One place of the pool that the destination is known by, and what a match on it rests on.
    struct Key {
        let place: UInt32

        /// What the match rests on where the destination is exactly what the place names: the host itself or, for a
        /// category or a service, a host or an address the knowledge base lists. `nil` where it is not.
        var exact: MatchBasis?

        /// What the match rests on where the destination is a name under the domain. `nil` where it is not.
        var under: MatchBasis?

        /// What a match rests on for an entry on the domain, the category or the service.
        ///
        /// With `isUnderUnconfirmed`, an entry's bit 4, a name under a domain is no confirmed match: the suffix list
        /// was not known, so the domain may be one whose names belong to many.
        func basis(isUnderUnconfirmed: Bool) -> MatchBasis? {
            guard let under else { return exact }
            return max(exact ?? .unconfirmed, isUnderUnconfirmed ? .unconfirmed : under)
        }
    }

    /// The names given for the destination and the domains above them, as far as the pool holds them, in the pool's
    /// order and each once.
    let names: KeyTable

    /// The categories and services the destination belongs to, in the pool's order and each once: through every domain
    /// of theirs a name is under and every block of theirs that holds the address, and never through a domain many
    /// customers share. Only unconfirmed where another's lies closer (`DestinationGroups`).
    let groups: KeyTable

    /// The remote address, if it is known.
    let address: PolicyAddress?

    /// The IPv4 address the remote address carries, which only an entry that tightens may match, unconfirmed.
    let carried: PolicyAddress?

    /// The remote port, if it is known.
    let port: UInt16?

    /// Which side opened the flow, if it is known.
    let direction: Direction?

    init(_ destination: FlowDestination, _ places: DestinationPlaces, table: TableReader, index: TableIndex) {
        var names: [Key] = []
        for (given, basis) in [(places.bound, MatchBasis.confirmed), (places.claimed, .unconfirmed)] {
            for name in given {
                for place in name.domains {
                    let isWhole = place == name.name
                    names.append(Key(place: place, exact: isWhole ? basis : nil, under: isWhole ? nil : basis))
                }
            }
        }
        self.names = KeyTable(names)

        var groups = DestinationGroups(table)
        groups.add(places, domains: self.names.keys)
        address = destination.address
        carried = destination.nat64Address
        for (address, basis) in [(address, MatchBasis.confirmed), (carried, .unconfirmed)] {
            guard let address else { continue }
            groups.add(address, basis, lengths: index.classes.lengths(address.family))
        }
        self.groups = KeyTable(groups.keys)
        port = destination.port
        direction = if case let .known(direction) = destination.direction {
            direction
        } else {
            nil
        }
    }

    /// What an entry's direction and ports let the flow match on, or `nil` if they do not (`ScopeEntry.admission`).
    func admission(_ terms: TableEntryTerms) -> MatchBasis? {
        var basis = MatchBasis.confirmed
        if let direction {
            guard direction == terms.direction else { return nil }
        } else {
            basis = .unconfirmed
        }
        guard let ports = terms.ports else { return basis }
        guard let port else { return .unconfirmed }
        return ports.contains(port) ? basis : nil
    }
}
