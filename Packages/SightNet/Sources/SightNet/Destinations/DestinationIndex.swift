// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The knowledge base's domains, indexed so that a lookup tries each suffix of a host once, longest first.
///
/// One table maps a domain's bytes to the service that lists it and whether it is shared. No domain is in it twice, so
/// the longest match is the answer and never depends on the order of the services in the file. Within one service, no
/// domain is under another, except one of its own under one of its shared domains.
struct DestinationIndex: Sendable {
    /// What one domain of the table stands for, in eight bytes.
    struct Entry: Sendable {
        /// The place of the service in the file.
        let service: Int32
        /// The place of the domain among the service's domains and then its shared domains.
        let slot: UInt16
        /// Whether a match through it is shared.
        let isShared: Bool

        /// The domain, from the services the index was made from.
        func domain(in services: [DestinationService]) -> HostName {
            let listed = services[Int(service)]
            let place = Int(slot)
            return place < listed.domains.count
                ? listed.domains[place] : listed.sharedDomains[place - listed.domains.count]
        }
    }

    /// A domain's bytes, compared and hashed byte for byte: the public suffix list's key. A lookup makes one from a
    /// slice of the host's own bytes, so it allocates nothing.
    typealias Key = SuffixIndex.Key

    private let table: [Key: Entry]

    /// An index of no domain.
    init() {
        table = [:]
    }

    /// Indexes every domain of the services, or refuses them: a domain listed twice in the file, or under another
    /// domain of its own service, unless it is one of its own under one of its shared domains. With
    /// `everyMatchShared`, a match through any domain is shared (destinations.md §6.5).
    init(_ services: [DestinationService], everyMatchShared: Bool) throws(DestinationRefusal) {
        // The reader holds a service to 40 domains; this keeps each place inside its entry's field whatever the caller.
        // A file holds at most 2,048 services, and no array could hold the 2^31 that would not fit an `Int32`.
        guard services.allSatisfy({ $0.domains.count + $0.sharedDomains.count <= Int(UInt16.max) }) else {
            throw .tooManyDomains
        }
        var table: [Key: Entry] = [:]
        table.reserveCapacity(services.reduce(0) { $0 + $1.domains.count + $1.sharedDomains.count })
        for (place, service) in services.enumerated() {
            for (slot, domain) in (service.domains + service.sharedDomains).enumerated() {
                let key = Key(bytes: domain.untrustedBytes[...])
                guard table[key] == nil else { throw .repeatedDomain }
                let isShared = slot >= service.domains.count || everyMatchShared
                table[key] = Entry(service: Int32(place), slot: UInt16(slot), isShared: isShared)
            }
        }
        // A second pass, once every domain is in: a domain under another of its own service. Every shorter suffix is
        // tried, since one of another service's domains may sit between the two.
        for (place, service) in services.enumerated() {
            for (slot, domain) in (service.domains + service.sharedDomains).enumerated() {
                let isOwn = slot < service.domains.count
                let bytes = domain.untrustedBytes
                var start = 0
                while let dot = bytes[start...].firstIndex(of: NameBytes.dot) {
                    start = dot + 1
                    if let entry = table[Key(bytes: bytes[start...])], entry.service == Int32(place),
                       !Self.mayNest(own: isOwn, under: entry, of: service)
                    {
                        throw .nestedDomain
                    }
                }
            }
        }
        self.table = table
    }

    /// Whether a domain of a service may sit under another of the same service, `outer`: only a domain of its own
    /// under one of its shared domains (destinations.md §6.1), so that a provider can list its own `www.fastly.net`
    /// beneath its shared `fastly.net`. Each domain's list decides it, never `isShared`, which `everyMatchShared` makes
    /// true for every domain: one file must read, or be refused, whatever the state of the public suffix list.
    private static func mayNest(own isOwn: Bool, under outer: Entry, of service: DestinationService) -> Bool {
        isOwn && Int(outer.slot) >= service.domains.count
    }

    /// The longest domain the host is, or is under, or `nil` if there is none: each suffix of the host that starts at a
    /// label is tried once, longest first, and the first the table holds is the answer. Every domain has at least two
    /// labels, so a suffix of one label is not tried. It allocates nothing.
    func longestMatch(_ host: HostName) -> Entry? {
        let bytes = host.untrustedBytes
        var start = 0
        while let dot = bytes[start...].firstIndex(of: NameBytes.dot) {
            if let entry = table[Key(bytes: bytes[start...])] {
                return entry
            }
            start = dot + 1
        }
        return nil
    }
}
