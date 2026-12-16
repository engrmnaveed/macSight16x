// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy

// Knowledge base files for the adapter's tests, as JSON text a test writes and the real reader reads. Every service,
// owner, domain and source is made up, under the names reserved for examples (`example`, `test`); none is a real
// service (hard rule 8), and no file is read from disk. The suffix list is the bundled one, or one that was not read.

/// A service as a test writes it into a file.
struct KnowledgeService {
    let key: String
    let category: DestinationCategory
    let domains: [String]
    let shared: [String]

    init(_ key: String, _ category: DestinationCategory, domains: [String], shared: [String] = []) {
        self.key = key
        self.category = category
        self.domains = domains
        self.shared = shared
    }

    /// The service as schema 1 states it. Its name follows the start of its key (a name is at most 64 bytes), so that
    /// no two services of a test share one.
    var json: String {
        let list: ([String]) -> String = { "[" + $0.map { "\"\($0)\"" }.joined(separator: ",") + "]" }
        return """
        {"key":"\(key)","name":"Example \(key.prefix(40))","owner":"Example Owner","category":"\(category.rawValue)",\
        "description":"Made up for tests.","domains":\(list(domains)),"sharedDomains":\(list(shared)),\
        "sources":["https://example.test/n"]}
        """
    }
}

enum KnowledgeBaseFixture {
    /// The digest a test hands the adapter with a file: 32 bytes, so its first 8 are 1 to 8.
    static let digest: [UInt8] = (1 ... 32).map { UInt8($0) }

    static func file(sequence: Int = 5, _ services: [KnowledgeService]) -> [UInt8] {
        Array("""
        {"schema":1,"kind":"destinations","sequence":\(sequence),"updated":"2026-12-16",\
        "services":[\(services.map(\.json).joined(separator: ","))]}
        """.utf8)
    }

    /// Reads a file against a suffix list: the bundled one unless a test names another.
    static func read(
        _ services: [KnowledgeService],
        sequence: Int = 5,
        suffixes: PublicSuffixList = TableFixture.suffixes
    ) throws(DestinationRefusal) -> DestinationKnowledgeBase {
        try DestinationKnowledgeBase(decoding: file(sequence: sequence, services), suffixes: suffixes)
    }

    /// The classes of a file, as the adapter makes them.
    static func classes(
        _ services: [KnowledgeService],
        suffixes: PublicSuffixList = TableFixture.suffixes
    ) throws -> DestinationClasses {
        try DestinationClasses(knowledgeBase: read(services, suffixes: suffixes), digest: digest)
    }

    /// A compiler for a file and the fixture registry.
    static func compiler(
        _ services: [KnowledgeService],
        suffixes: PublicSuffixList = TableFixture.suffixes
    ) throws -> PolicyCompiler {
        try PolicyCompiler(
            registry: TableFixture.registry,
            registryIdentity: TableFixture.registryIdentity,
            knowledgeBase: read(services, suffixes: suffixes),
            knowledgeBaseDigest: digest
        )
    }

    // MARK: The services the plan names

    /// A: `cloud.example`, model providers. B: `models.cloud.example`, own to another service, nested under A's domain.
    /// C: `pages.cloud.example`, shared by a third service, nested under A's domain. D: `www.fastly.net`, own to a
    /// service that also lists `fastly.net` as shared, a name with a public suffix beneath it.
    static let nesting: [KnowledgeService] = [
        KnowledgeService("example-cloud", .modelProviders, domains: ["cloud.example"]),
        KnowledgeService("example-models", .analytics, domains: ["models.cloud.example"]),
        KnowledgeService(
            "example-pages",
            .contentDelivery,
            domains: ["pages-host.example"],
            shared: ["pages.cloud.example"]
        ),
        KnowledgeService("example-edge", .contentDelivery, domains: ["www.fastly.net"], shared: ["fastly.net"]),
    ]

    /// One service in each category, on its own domain.
    static let everyCategory: [KnowledgeService] = DestinationCategory.allCases.map {
        KnowledgeService("example-\($0.rawValue)", $0, domains: ["\($0.rawValue).example"])
    }
}

/// What the table says a name is, read from the table's records alone: its longest class's service, domain and whether
/// it is shared. The strings are read through `TableReference`, as the other tests do.
enum TableClassLookup {
    struct Found: Equatable {
        let service: String
        let domain: String
        let isShared: Bool
    }

    /// The table's classes as `(domain, found)`, for the names only.
    static func classes(of table: DecisionTable) -> [(domain: HostName, found: Found)] {
        table.classes.compactMap { item in
            guard case let .name(place, shared) = item.pattern else { return nil }
            let domain = TableReference.domain(table, place)
            let service = table.services[Int(item.service)]
            return (
                domain.host,
                Found(service: TableReference.text(table, service.key), domain: domain.text, isShared: shared)
            )
        }
    }

    /// The longest class a name is, or is under: what the filter's scoring reads.
    static func longest(_ name: HostName, in classes: [(domain: HostName, found: Found)]) -> Found? {
        classes.filter { name.isWithin($0.domain) }.max { $0.domain.labelCount < $1.domain.labelCount }?.found
    }
}
