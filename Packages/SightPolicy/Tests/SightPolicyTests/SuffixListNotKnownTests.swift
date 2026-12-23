// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What each kind of entry on a category or a service does with the public suffix list known, not read and refused
/// (policy-engine §8.2), from a knowledge base file to a verdict.
@Suite("Categories and services while the suffix list is not known")
struct SuffixListNotKnownTests {
    /// Where an entry stands in a policy.
    enum Kind: CaseIterable {
        case never, stopRule, alwaysAsk, holdRule, noteRule, mayReach, passRule

        var verdict: Verdict {
            switch self {
            case .never, .stopRule: .stop
            case .alwaysAsk, .holdRule: .hold
            case .noteRule: .note
            case .mayReach, .passRule: .pass
            }
        }
    }

    /// Where a name stands to the domains of an entry's category or service.
    enum Place: CaseIterable {
        /// It is one of the own domains.
        case own
        /// It is under one of the own domains.
        case underOwn
        /// It is a shared domain, or under one, and under none of the own domains.
        case shared
        /// It is none of these.
        case elsewhere
    }

    struct Case {
        let target: ScopeEntry.Target
        let place: Place
        let name: String
    }

    static func service(_ key: String) -> ScopeEntry.Target {
        .service(try! ServiceKey(key))
    }

    /// Names of `KnowledgeBaseFixture.nesting`, each for a service and for its category.
    static let cases: [Case] = [
        (service("example-cloud"), .category(.modelProviders), Place.own, ["cloud.example"]),
        (service("example-cloud"), .category(.modelProviders), .underOwn, ["api.cloud.example", "a.b.cloud.example"]),
        (service("example-edge"), .category(.contentDelivery), .own, ["www.fastly.net"]),
        (service("example-edge"), .category(.contentDelivery), .underOwn, ["x.www.fastly.net"]),
        (service("example-edge"), .category(.contentDelivery), .shared, ["fastly.net", "shop.fastly.net"]),
        (
            service("example-pages"), .category(.contentDelivery), .shared,
            ["pages.cloud.example", "customer.pages.cloud.example"]
        ),
        (
            service("example-cloud"), .category(.modelProviders), .elsewhere,
            ["other.example", "notcloud.example", "example", "cloud.example.other.test"]
        ),
    ].flatMap { service, category, place, names in
        names.flatMap { name in [service, category].map { Case(target: $0, place: place, name: name) } }
    }

    /// The table of policy-engine §8.2: how an entry of a verdict may be used for a name, or `nil` for no match.
    static func expected(_ verdict: Verdict, _ place: Place, isListKnown: Bool) -> MatchUse? {
        switch (place, verdict) {
        case (.own, _): .decides
        case (.underOwn, .stop): .decides
        case (.underOwn, .hold), (.underOwn, .note): isListKnown ? .decides : .floor
        case (.underOwn, .pass): isListKnown ? .decides : nil
        case (.shared, _), (.elsewhere, _): nil
        }
    }

    /// A policy with one entry and then a later step that stops, or one that passes.
    static func policy(_ kind: Kind, on target: ScopeEntry.Target, laterStops: Bool) -> Policy {
        let entry = ScopeEntry(target)
        var scope = CompileCase.scope(1, mayReach: laterStops ? [] : [ScopeEntry(.anywhere)])
        scope.onNew = .stop
        var rules: [Rule] = []
        switch kind {
        case .never: scope.never = [entry]
        case .alwaysAsk: scope.alwaysAsk = [entry]
        case .mayReach: scope.mayReach.append(entry)
        case .stopRule, .holdRule, .noteRule, .passRule:
            rules = [Rule(
                id: TableFixture.ruleID(1),
                subject: .actor(Fixture.agentActor),
                destination: entry,
                verdict: kind.verdict
            )]
        }
        return CompileCase.policy(scopes: [scope], rules: rules)
    }

    /// The verdict for a name bound to the flow under such a policy.
    static func verdict(_ kind: Kind, _ item: Case, laterStops: Bool, suffixes: PublicSuffixList) throws -> Verdict {
        let table = try KnowledgeBaseFixture.compiler(KnowledgeBaseFixture.nesting, suffixes: suffixes)
            .compile(policy(kind, on: item.target, laterStops: laterStops))
        // What the filter would read: the table's bytes, which the decoder checks.
        let decoded = try TableDecoder.decode(TableEncoder.encode(table))
        return TableReference(decoded)
            .verdict(.init(actor: Fixture.agentActor, destination: Fixture.named(item.name)))
    }

    static let lists: [(name: String, list: PublicSuffixList)] = [
        ("known", TableFixture.suffixes),
        ("not read", .notRead),
        ("refused", DestinationClassesAdapterTests.refused),
    ]

    /// Whether an entry decided, was a floor or did not match shows in two verdicts: with a later step that stops, only
    /// one that decides keeps its own; with a later one that passes, one that does not match gives Pass.
    @Test(arguments: Kind.allCases)
    func `each kind of entry does what the table of policy-engine says, for every kind of name and list`(
        _ kind: Kind
    ) throws {
        for (which, list) in Self.lists {
            for item in Self.cases {
                let use = Self.expected(kind.verdict, item.place, isListKnown: which == "known")
                let label = "\(kind), \(item.target), \(item.name), list \(which)"
                #expect(
                    try Self.verdict(kind, item, laterStops: true, suffixes: list)
                        == (use == .decides ? kind.verdict : .stop),
                    "\(label), then a Stop"
                )
                #expect(
                    try Self.verdict(kind, item, laterStops: false, suffixes: list)
                        == (use == nil ? .pass : kind.verdict),
                    "\(label), then a Pass"
                )
            }
        }
        #expect(Set(Self.cases.map(\.place)) == Set(Place.allCases))
    }

    /// With the list not known a name under another service's domain, nested beneath, is one more name under the
    /// domain: a Never covers it, and an entry that lets flows through does not.
    @Test func `with the list not known another service's names beneath a domain are stopped and never let through`()
        throws
    {
        for target in [Self.service("example-cloud"), .category(.modelProviders)] {
            for name in ["models.cloud.example", "x.models.cloud.example", "customer.pages.cloud.example"] {
                let item = Case(target: target, place: .underOwn, name: name)
                for list in [PublicSuffixList.notRead, DestinationClassesAdapterTests.refused] {
                    #expect(try Self.verdict(.never, item, laterStops: false, suffixes: list) == .stop, "\(name)")
                    #expect(try Self.verdict(.mayReach, item, laterStops: true, suffixes: list) == .stop, "\(name)")
                    #expect(try Self.verdict(.passRule, item, laterStops: true, suffixes: list) == .stop, "\(name)")
                }
            }
        }
    }

    /// What a list that is not known costs in the table is nothing: the services, the classes and the strings are the
    /// same records, and only the header and the entries say that the list was not known.
    @Test func `the table has the same classes, record counts and length whether the list is known or not`() throws {
        let targets: [ScopeEntry.Target] = KnowledgeBaseFixture.nesting.map { Self.service($0.key) }
            + CategoryKey.known.map(ScopeEntry.Target.category) + [.domain(Fixture.domain("other.example")), .anywhere]
        let entries = targets.map { ScopeEntry($0) }
        var scope = CompileCase.scope(1, mayReach: entries, never: entries)
        scope.alwaysAsk = entries
        let pairs = Verdict.allCases.flatMap { verdict in entries.map { (verdict: verdict, entry: $0) } }
        let rules = pairs.enumerated().map { index, pair in
            Rule(
                id: TableFixture.ruleID(index),
                subject: .everyone,
                destination: pair.entry,
                verdict: pair.verdict
            )
        }
        let policy = CompileCase.policy(scopes: [scope], rules: rules)
        let known = try KnowledgeBaseFixture.compiler(KnowledgeBaseFixture.nesting).compile(policy)
        #expect(!known.header.suffixListNotKnown)
        for list in [PublicSuffixList.notRead, DestinationClassesAdapterTests.refused] {
            let notKnown = try KnowledgeBaseFixture.compiler(KnowledgeBaseFixture.nesting, suffixes: list)
                .compile(policy)
            #expect(notKnown.header.suffixListNotKnown)
            #expect(notKnown.classes == known.classes)
            #expect(notKnown.services == known.services)
            #expect(notKnown.pool == known.pool)
            for section in TableSection.allCases {
                #expect(notKnown.count(section) == known.count(section), "\(section)")
            }
            #expect(TableEncoder.encode(notKnown).count == TableEncoder.encode(known).count)
        }
    }
}
