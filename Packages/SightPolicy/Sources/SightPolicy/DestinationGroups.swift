// SPDX-License-Identifier: Apache-2.0

/// The categories and services one flow's destination belongs to, read from the table's classes for the entries that
/// name them (policy-engine §8.2).
///
/// Every domain of a service's that a name is under counts, and every block of its that holds the address, so that an
/// entry which stops covers all of them. Only the longest says whose the name or the address is, so only through that
/// one is a match as sure as the name or the address. What lies beneath another's domain, or beneath one that many
/// customers share, is no part of what an entry lets through.
struct DestinationGroups {
    /// A key for the service and one for its category for each class met, in no order. One place may come many times.
    private(set) var keys: [DestinationKeys.Key] = []

    private let table: TableReader

    /// Whose a class domain is.
    private struct Owner {
        /// `nil` where many customers share the domain.
        let service: TableService?
    }

    init(_ table: TableReader) {
        self.table = table
    }

    /// Adds what the names belong to. `domains` holds the names and the domains above them, each once. Each class and
    /// its service is read once, however many of the names are under it.
    mutating func add(_ places: DestinationPlaces, domains: [DestinationKeys.Key]) {
        var owners: [UInt32: Owner] = [:]
        for domain in domains {
            guard let found = table.nameClass(domain.place) else { continue }
            let owner = Owner(service: found.isShared ? nil : table.services[Int(found.service)])
            owners[domain.place] = owner
            add(owner.service, exact: nil, under: .unconfirmed)
        }
        for name in places.bound {
            add(name, .confirmed, among: owners)
        }
        for name in places.claimed {
            add(name, .unconfirmed, among: owners)
        }
    }

    /// Adds what an address belongs to. `lengths` are those of the class blocks of its family, longest first.
    mutating func add(_ address: PolicyAddress, _ basis: MatchBasis, lengths: [UInt8]) {
        var basis = basis
        for length in lengths {
            guard let service = table.service(holding: address, length: length) else { continue }
            add(table.services[Int(service)], exact: basis, under: nil)
            basis = .unconfirmed
        }
    }

    /// Adds whose a name is: the owner of the longest class domain it is, or is under.
    private mutating func add(_ name: NamePlaces, _ basis: MatchBasis, among owners: [UInt32: Owner]) {
        guard let longest = name.domains.last(where: { owners[$0] != nil }) else { return }
        let isWhole = longest == name.name
        add(owners[longest]?.service, exact: isWhole ? basis : nil, under: isWhole ? nil : basis)
    }

    private mutating func add(_ service: TableService?, exact: MatchBasis?, under: MatchBasis?) {
        guard let service else { return }
        keys.append(DestinationKeys.Key(place: service.key, exact: exact, under: under))
        keys.append(DestinationKeys.Key(place: service.category, exact: exact, under: under))
    }
}
