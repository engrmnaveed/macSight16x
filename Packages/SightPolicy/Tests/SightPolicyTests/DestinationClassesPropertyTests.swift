// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The ticket's property (M3-22 part a): over random knowledge base files, read with the bundled list and with a list
/// that was not read, a name's longest class in the compiled table is the answer of the knowledge base's own lookup.
@Suite("Compiled classes against the knowledge base's lookup")
struct DestinationClassesPropertyTests {
    /// A random file made only of what the reader accepts, with the names a test asks about.
    struct RandomFile {
        let services: [KnowledgeService]
        let probes: [String]
        /// Whether a domain of one service lies under a domain of another, or an own one under its own shared one.
        let nests: Bool

        /// Bases a service may own, and bases that have a public suffix beneath them and so may only be shared (the
        /// bundled list's `fastly.net`, `github.io` and the base of `*.kawasaki.jp`).
        static let ownBases = ["a.example", "b.example", "c.test", "d.example"]
        static let sharedOnlyBases = ["fastly.net", "github.io", "kawasaki.jp"]
        static let prefixes = ["x", "y", "www"]

        static func candidates() -> [String] {
            var names: [String] = []
            for base in ownBases + sharedOnlyBases {
                names.append(base)
                for first in prefixes {
                    names.append("\(first).\(base)")
                    for second in prefixes where second != first {
                        names.append("\(second).\(first).\(base)")
                    }
                }
            }
            names += ["city.kawasaki.jp", "www.city.kawasaki.jp"]
            return names
        }

        init?(seed: UInt64) {
            var random = TableRandom(seed: seed)
            let count = 1 + random.below(5)
            // In one file of three only two categories, so that services of one category nest too.
            let categories = DestinationCategory.allCases.prefix(seed.isMultiple(of: 3) ? 2 : .max)
            var drawn: [(own: [String], shared: [String])] = Array(repeating: ([], []), count: count)
            func make() -> [KnowledgeService] {
                (0 ..< count).map {
                    KnowledgeService(
                        "service-\($0)",
                        categories[$0 % categories.count],
                        domains: drawn[$0].own,
                        shared: drawn[$0].shared
                    )
                }
            }
            for name in random.shuffled(Self.candidates()).prefix(6 + random.below(18)) {
                let place = random.below(count)
                let shared = random.chance(3)
                if shared {
                    drawn[place].shared.append(name)
                } else {
                    drawn[place].own.append(name)
                }
                // A candidate the reader refuses (a name twice, nesting it does not allow, a suffix beneath an own
                // domain) is taken out again, so that every file here is one the reader accepts.
                guard (try? KnowledgeBaseFixture.read(make().filter { !$0.domains.isEmpty })) != nil else {
                    if shared {
                        drawn[place].shared.removeLast()
                    } else {
                        drawn[place].own.removeLast()
                    }
                    continue
                }
            }
            // A service needs an own domain here (a service with only shared ones is tested separately).
            services = make().filter { !$0.domains.isEmpty }
            guard !services.isEmpty else { return nil }
            let listed = services.flatMap { $0.domains + $0.shared }
            nests = services.contains { service in
                (service.domains + service.shared).contains { name in
                    listed.contains { other in
                        other != name && HostName(ObservedString(name))?
                            .isWithin(HostName(ObservedString(other))!) == true
                    }
                }
            }
            probes = Self.probes(around: listed)
        }

        /// The listed names, names under them, their parents and a few others.
        static func probes(around listed: [String]) -> [String] {
            var probes = Set(listed)
            for name in listed {
                probes.insert("p.\(name)")
                probes.insert("p.q.\(name)")
                probes.insert("other-\(name)")
                if let dot = name.firstIndex(of: ".") {
                    probes.insert(String(name[name.index(after: dot)...]))
                }
            }
            probes.formUnion([
                "unrelated.example",
                "x.unrelated.test",
                "shop.fastly.net",
                "me.github.io",
                "kawasaki.jp",
            ])
            return probes.sorted()
        }
    }

    /// What the knowledge base's lookup says: the service's key, the domain that matched and whether it is shared; or
    /// `nil` if no service matches.
    static func lookup(_ knowledge: DestinationKnowledgeBase, _ name: String) -> TableClassLookup.Found? {
        switch knowledge.lookUp(TableFixture.observed(name)) {
        case let .service(match):
            TableClassLookup.Found(
                service: match.service.key.rawValue,
                domain: match.matchedDomain.untrusted,
                isShared: match.isShared
            )
        case .thisMacOnly, .notRecognized, .bareAddress, .notAHostName: nil
        }
    }

    /// What the classes must say of a name: the service and the domain of the knowledge base's lookup, and whether that
    /// domain is one the file lists as shared. With the list known that is the lookup's whole answer. With it not known
    /// the lookup calls every match shared, for screens, and the table's header says that the list was not known.
    static func expected(
        _ knowledge: DestinationKnowledgeBase,
        _ file: RandomFile,
        _ name: String
    ) -> TableClassLookup.Found? {
        guard let answer = lookup(knowledge, name) else { return nil }
        let isListedAsShared = file.services.contains { $0.shared.contains(answer.domain) }
        #expect(answer.isShared == (isListedAsShared || knowledge.suffixCheck != .checked), "\(name)")
        return TableClassLookup.Found(service: answer.service, domain: answer.domain, isShared: isListedAsShared)
    }

    static let lists: [(String, PublicSuffixList)] = [
        ("bundled list", TableFixture.suffixes), ("list not read", .notRead),
    ]

    @Test func `a name's longest class in the table is the answer of the knowledge base's lookup`() throws {
        var tally = Tally()
        for seed in FuzzRun(defaultCount: 120).seeds {
            guard let file = RandomFile(seed: seed) else { continue }
            for (which, suffixes) in Self.lists {
                let knowledge = try KnowledgeBaseFixture.read(file.services, suffixes: suffixes)
                let classes = try DestinationClasses(knowledgeBase: knowledge, digest: KnowledgeBaseFixture.digest)
                let compiler = try PolicyCompiler(
                    registry: TableFixture.registry,
                    registryIdentity: TableFixture.registryIdentity,
                    knowledgeBase: knowledge,
                    knowledgeBaseDigest: KnowledgeBaseFixture.digest
                )
                let table = try compiler.compile(CompileCase.policy())
                let inTable = TableClassLookup.classes(of: table)
                #expect(
                    Set(table.services.map { TableReference.text(table, $0.key) }) == Set(file.services.map(\.key)),
                    "seed \(seed), \(which)"
                )
                #expect(table.header.suffixListNotKnown == (knowledge.suffixCheck != .checked), "seed \(seed)")
                for name in file.probes {
                    let expected = Self.expected(knowledge, file, name)
                    let host = TableFixture.observed(name)
                    let match = classes.match(host).map {
                        TableClassLookup.Found(
                            service: $0.service.key.rawValue,
                            domain: $0.domain.text,
                            isShared: $0.isShared
                        )
                    }
                    #expect(match == expected, "seed \(seed), \(which), \(name)")
                    #expect(TableClassLookup.longest(host, in: inTable) == expected, "seed \(seed), \(which), \(name)")
                    tally.add(expected, list: which, in: file)
                }
                tally.nests += file.nests ? 1 : 0
            }
        }
        // The files reach the interesting cases: a name nobody has, an own match, a shared match, and nesting.
        #expect(tally.unmatched > 0 && tally.own > 0 && tally.shared > 0 && tally.nests > 0, "\(tally)")
        #expect(tally.ownWithListNotRead > 0, "an own domain stays the service's own with a list not read")
        // Both nestings the ticket names: an own domain of one service, and a shared one, beneath another's own domain.
        #expect(tally.ownBeneathAnother > 0 && tally.sharedBeneathAnother > 0, "\(tally)")
    }

    /// What the reader counts for a file is what the adapter adds to the pool, to the byte: with no registry and no
    /// policy, the table's strings are the knowledge base's and the pool's size is the count. With the fixture registry
    /// and a policy that names the same keys and categories, the pool keeps each string once, so it adds no more.
    @Test func `what the reader counts for a file is what the adapter adds to the pool`() throws {
        var checked = 0
        for seed in FuzzRun(defaultCount: 120).seeds {
            guard let file = RandomFile(seed: seed) else { continue }
            for (which, suffixes) in Self.lists {
                let knowledge = try KnowledgeBaseFixture.read(file.services, suffixes: suffixes)
                let bare = try PolicyCompiler(
                    registry: TableFixture.emptyRegistry,
                    registryIdentity: TableFixture.registryIdentity,
                    knowledgeBase: knowledge,
                    knowledgeBaseDigest: KnowledgeBaseFixture.digest
                ).compile(CompileCase.policy())
                #expect(bare.count(.strings) == knowledge.tablePoolBytes, "seed \(seed), \(which)")
                let beside = try PolicyCompiler(
                    registry: TableFixture.registry,
                    registryIdentity: TableFixture.registryIdentity,
                    knowledgeBase: knowledge,
                    knowledgeBaseDigest: KnowledgeBaseFixture.digest
                ).compile(TableFixture.policy)
                let without = try PolicyCompiler(
                    registry: TableFixture.registry,
                    registryIdentity: TableFixture.registryIdentity,
                    classes: .none,
                    suffixes: suffixes
                ).compile(TableFixture.policy)
                #expect(
                    beside.count(.strings) - without.count(.strings) <= knowledge.tablePoolBytes,
                    "seed \(seed), \(which)"
                )
                checked += 1
            }
        }
        #expect(checked > 100)
    }

    struct Tally {
        var unmatched = 0
        var own = 0
        var shared = 0
        var nests = 0
        var ownWithListNotRead = 0
        /// Matches through an own or a shared domain that lies beneath an own domain of another service.
        var ownBeneathAnother = 0
        var sharedBeneathAnother = 0

        mutating func add(_ found: TableClassLookup.Found?, list: String, in file: RandomFile) {
            guard let found else {
                unmatched += 1
                return
            }
            let domain = TableFixture.observed(found.domain)
            let isBeneathAnother = file.services.contains { service in
                service.key != found.service
                    && service.domains.contains { domain.isWithin(TableFixture.observed($0)) }
            }
            if found.isShared {
                shared += 1
                sharedBeneathAnother += isBeneathAnother ? 1 : 0
            } else {
                own += 1
                ownBeneathAnother += isBeneathAnother ? 1 : 0
                ownWithListNotRead += list == "list not read" ? 1 : 0
            }
        }
    }
}
