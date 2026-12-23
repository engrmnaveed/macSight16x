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
    let names: [Key]

    /// The categories and services the destination belongs to, in the pool's order and each once: through every domain
    /// of theirs a name is under and every block of theirs that holds the address, never only the longest, and never
    /// through a domain many customers share.
    let groups: [Key]

    /// The remote address, if it is known.
    let address: PolicyAddress?

    /// The IPv4 address the remote address carries, which only an entry that tightens may match, unconfirmed.
    let carried: PolicyAddress?

    /// The remote port, if it is known.
    let port: UInt16?

    /// Which side opened the flow, if it is known.
    let direction: Direction?

    init(_ destination: FlowDestination, table: DecisionTable, index: TableIndex) {
        var names: [Key] = []
        let given = [(destination.boundNames, MatchBasis.confirmed), (destination.claimedNames, .unconfirmed)]
        for (given, basis) in given {
            for name in given {
                let places = table.pool.places(of: name)
                for place in places.domains {
                    let isWhole = place == places.name
                    names.append(Key(place: place, exact: isWhole ? basis : nil, under: isWhole ? nil : basis))
                }
            }
        }
        self.names = Self.merged(names)

        var groups: [Key] = []
        func add(_ service: UInt32, exact: MatchBasis?, under: MatchBasis?) {
            let service = table.services[Int(service)]
            groups.append(Key(place: service.key, exact: exact, under: under))
            groups.append(Key(place: service.category, exact: exact, under: under))
        }
        for name in self.names {
            if let found = table.nameClass(name.place), !found.isShared {
                add(found.service, exact: name.exact, under: name.under)
            }
        }
        address = destination.address
        carried = destination.nat64Address
        for (address, basis) in [(address, MatchBasis.confirmed), (carried, .unconfirmed)] {
            guard let address else { continue }
            for length in index.classes.lengths(address.family) {
                if let service = table.service(holding: address, length: length) {
                    add(service, exact: basis, under: nil)
                }
            }
        }
        self.groups = Self.merged(groups)
        port = destination.port
        direction = if case let .known(direction) = destination.direction {
            direction
        } else {
            nil
        }
    }

    /// Keys in the order of their places, each place once with the strongest match it has.
    private static func merged(_ keys: [Key]) -> [Key] {
        var merged: [Key] = []
        merged.reserveCapacity(keys.count)
        for key in keys.sorted(by: { $0.place < $1.place }) {
            guard let last = merged.last, last.place == key.place else {
                merged.append(key)
                continue
            }
            merged[merged.count - 1].exact = strongest(last.exact, key.exact)
            merged[merged.count - 1].under = strongest(last.under, key.under)
        }
        return merged
    }

    private static func strongest(_ one: MatchBasis?, _ other: MatchBasis?) -> MatchBasis? {
        guard let one, let other else { return one ?? other }
        return max(one, other)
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
