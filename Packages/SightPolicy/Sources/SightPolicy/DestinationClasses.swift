// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// The destination knowledge base as the compiler is given it: services, each with its key, category, domains,
/// shared domains, blocks, ports and how it counts in the score.
///
/// It stands in for the knowledge base of M2-09 until that reader exists; an adapter will make one from it. The
/// compiler compiles it once into the table's `services` and `classes` sections, which both scoring and the entries
/// for a category or a service are matched through. It is not `Codable`: it is made from a knowledge base that was
/// read and checked, never stored.
public struct DestinationClasses: Sendable, Hashable {
    /// Which knowledge base it was made from: its sequence and the first 8 bytes of its digest. The table's header
    /// carries it, so the filter and the app can tell which one a table was compiled with.
    public struct Identity: Sendable, Hashable {
        /// The knowledge base's sequence.
        public let sequence: UInt64

        /// The first 8 bytes of its digest.
        public let digestPrefix: [UInt8]

        /// The identity of a knowledge base from its sequence and its digest, or `nil` if the digest has fewer than
        /// 8 bytes. Only the first 8 are kept.
        public init?(sequence: UInt64, digest: some Collection<UInt8>) {
            guard digest.count >= 8 else { return nil }
            self.sequence = sequence
            digestPrefix = Array(digest.prefix(8))
        }

        private init(none _: Void) {
            sequence = 0
            digestPrefix = [UInt8](repeating: 0, count: 8)
        }

        /// No knowledge base: sequence 0 and a digest of zeros, which no file has.
        public static let none = Identity(none: ())
    }

    /// How a service counts in the score (policy-engine §4). The adapter sets these from the service's category.
    public struct Scoring: OptionSet, Sendable, Hashable {
        /// The raw bits, as the table stores them.
        public let rawValue: UInt8

        /// Makes a set of scoring bits.
        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        /// A kind of service often used to move data out: a file drop, a paste site, a tunnel, dynamic DNS.
        public static let movesDataOut = Scoring(rawValue: 1)

        /// A recognized model provider, code host or package registry, which lowers the score of a flow to it.
        public static let lowersScore = Scoring(rawValue: 2)

        /// Every bit this version defines.
        static let known: Scoring = [.movesDataOut, .lowersScore]
    }

    /// One service.
    public struct Service: Sendable, Hashable {
        /// Its key.
        public let key: ServiceKey

        /// Its category.
        public let category: CategoryKey

        /// Domains it is reached at; each covers every name under it.
        public let domains: [DomainName]

        /// Domains under which many customers' content is served. A match names the service but never widens a
        /// scope: a category or a service never expands into one.
        public let sharedDomains: [DomainName]

        /// Blocks of addresses it is reached at.
        public let blocks: [AddressRange]

        /// Ports it uses besides 80 and 443, sorted, each range once.
        public let ports: [PortRange]

        /// How it counts in the score.
        public let scoring: Scoring

        /// Makes a service, refusing one with no domain, shared domain or block, one that lists a domain or a block
        /// twice, and one with more than `TableLimits.portRangesPerService` port ranges.
        public init(
            key: ServiceKey,
            category: CategoryKey,
            domains: [DomainName],
            sharedDomains: [DomainName] = [],
            blocks: [AddressRange] = [],
            ports: [PortRange] = [],
            scoring: Scoring = []
        ) throws(CompileRefusal) {
            guard !(domains.isEmpty && sharedDomains.isEmpty && blocks.isEmpty) else {
                throw .serviceWithoutDestinations
            }
            let names = (domains + sharedDomains).map(\.host)
            guard Set(names).count == names.count, Set(blocks).count == blocks.count else {
                throw .destinationListedTwice
            }
            guard Set(ports).count <= TableLimits.portRangesPerService else { throw .tooManyPortRanges }
            self.key = key
            self.category = category
            self.domains = domains
            self.sharedDomains = sharedDomains
            self.blocks = blocks
            self.ports = Array(Set(ports)).sorted { ($0.lowest, $0.highest) < ($1.lowest, $1.highest) }
            self.scoring = scoring
        }
    }

    /// What a host name's longest match in the knowledge base found: the service, the domain that matched, and
    /// whether it is one of the service's shared domains.
    public struct Match: Sendable, Hashable {
        /// The service.
        public let service: Service
        /// The domain of the service that the name is, or is under.
        public let domain: DomainName
        /// Whether the domain is shared by many customers.
        public let isShared: Bool
    }

    /// The knowledge base it was made from.
    public let identity: Identity

    /// The services, sorted by key.
    public let services: [Service]

    /// Each domain's and shared domain's service and whether it is shared, for `match(_:)`.
    private let names: [HostName: Located]

    private struct Located: Sendable, Hashable {
        let service: Int
        let domain: DomainName
        let isShared: Bool
    }

    /// Makes the knowledge base the compiler reads, refusing two services with one key, a domain or a block listed
    /// twice anywhere, and more services than the table holds.
    public init(identity: Identity, services: [Service]) throws(CompileRefusal) {
        guard services.count <= TableSection.services.maximumCount else { throw .tooManyRecords(.services) }
        guard Set(services.map { Array($0.key.rawValue.utf8) }).count == services.count else {
            throw .serviceListedTwice
        }
        self.identity = identity
        self.services = services.sorted { $0.key.rawValue.utf8.lexicographicallyPrecedes($1.key.rawValue.utf8) }
        var names: [HostName: Located] = [:]
        var blocks: Set<AddressRange> = []
        for (index, service) in self.services.enumerated() {
            let located = service.domains.map { Located(service: index, domain: $0, isShared: false) }
                + service.sharedDomains.map { Located(service: index, domain: $0, isShared: true) }
            for place in located {
                guard names.updateValue(place, forKey: place.domain.host) == nil else {
                    throw .destinationListedTwice
                }
            }
            for block in service.blocks {
                guard blocks.insert(block).inserted else { throw .destinationListedTwice }
            }
        }
        self.names = names
    }

    /// No knowledge base: no service, so every category and service entry matches nothing.
    public static let none = DestinationClasses(empty: ())

    private init(empty _: Void) {
        identity = .none
        services = []
        names = [:]
    }

    /// The service a host name belongs to by its longest match: the service whose domain or shared domain is the
    /// name, or the longest one the name is under. `nil` if none is.
    public func match(_ name: HostName) -> Match? {
        var labels = name.labelCount
        while labels >= 1 {
            if let suffix = name.lastLabels(labels), let located = names[suffix] {
                return Match(service: services[located.service], domain: located.domain, isShared: located.isShared)
            }
            labels -= 1
        }
        return nil
    }
}
