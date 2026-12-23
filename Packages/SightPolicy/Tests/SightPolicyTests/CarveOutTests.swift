// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What an entry on a category or a service does where the domains and blocks of several services nest (policy-engine
/// §8.2). What lies beneath another's is no part of what it lets through; it is held or noted at least; and it is
/// stopped all the same.
@Suite("Categories and services with another's domain or block beneath theirs")
struct CarveOutTests {
    typealias Kind = SuffixListNotKnownTests.Kind

    /// The cloud owns `cloud.example`, shares a domain under it, and owns one again beneath the models service's. That
    /// service is of another category and owns `models.cloud.example`; a third shares `pages.cloud.example`. Two more
    /// are of the cloud's own category: one owns `tools.cloud.example`, one shares `drop.cloud.example`. The blocks
    /// nest alike. The knowledge base's reader refuses two nested domains of one service, and its files have no block,
    /// so these are made by hand.
    static let classes = try! DestinationClasses(identity: TableFixture.identity, services: [
        TableFixture.service(
            "example-cloud", "model-providers",
            domains: ["cloud.example", "eu.models.cloud.example"], shared: ["sites.cloud.example"],
            blocks: ["198.51.100.0/24", "198.51.100.72/29", "2001:db8:aa::/48"]
        ),
        TableFixture.service(
            "example-models", "analytics",
            domains: ["models.cloud.example"], blocks: ["198.51.100.64/26", "2001:db8:aa:1::/64"]
        ),
        TableFixture.service(
            "example-pages", "content-delivery",
            domains: ["pages-host.example"], shared: ["pages.cloud.example"]
        ),
        TableFixture.service(
            "example-tools", "model-providers",
            domains: ["tools.cloud.example"], blocks: ["198.51.100.128/26"]
        ),
        TableFixture.service(
            "example-drop", "model-providers",
            domains: ["drop-host.example"], shared: ["drop.cloud.example"]
        ),
    ])

    /// Where a destination stands to the domains and blocks of an entry's category or service.
    enum Place: CaseIterable {
        /// It is an own domain, or in an own block with no other's closer.
        case own
        /// It is under an own domain, with no other's and no shared one closer.
        case underOwn
        /// It is under an own domain or in an own block, and the closest is another's or shared.
        case beneathAnother
        /// It is under no own domain and in no own block.
        case elsewhere
    }

    struct Case {
        let target: ScopeEntry.Target
        let place: Place
        let label: String
        let destination: FlowDestination
    }

    static let cloud = SuffixListNotKnownTests.service("example-cloud")
    static let models = SuffixListNotKnownTests.service("example-models")

    static let cases: [Case] = [
        (
            [cloud, .category(.modelProviders)], Place.own,
            ["cloud.example", "eu.models.cloud.example"], ["198.51.100.7", "198.51.100.73", "2001:db8:aa:2::1"]
        ),
        ([cloud, .category(.modelProviders)], .underOwn, ["api.cloud.example", "x.eu.models.cloud.example"], []),
        (
            [cloud, .category(.modelProviders)], .beneathAnother,
            [
                "models.cloud.example", "x.models.cloud.example",
                "pages.cloud.example", "customer.pages.cloud.example",
                "drop.cloud.example", "customer.drop.cloud.example",
                "sites.cloud.example", "customer.sites.cloud.example",
            ],
            ["198.51.100.70", "2001:db8:aa:1::1"]
        ),
        // Two services of one category, one beneath the other: another's for the service, the category's own.
        ([cloud], .beneathAnother, ["tools.cloud.example", "x.tools.cloud.example"], ["198.51.100.130"]),
        ([.category(.modelProviders)], .own, ["tools.cloud.example"], ["198.51.100.130"]),
        ([.category(.modelProviders)], .underOwn, ["x.tools.cloud.example"], []),
        ([models, .category(.analytics)], .own, ["models.cloud.example"], ["198.51.100.70", "2001:db8:aa:1::1"]),
        ([models, .category(.analytics)], .underOwn, ["x.models.cloud.example"], []),
        (
            [models, .category(.analytics)], .beneathAnother,
            ["eu.models.cloud.example", "x.eu.models.cloud.example"], ["198.51.100.73"]
        ),
        (
            [SuffixListNotKnownTests.service("example-pages"), .category(.contentDelivery)], .elsewhere,
            ["pages.cloud.example", "customer.pages.cloud.example"], ["198.51.100.7"]
        ),
        (
            [cloud, .category(.modelProviders)], .elsewhere,
            ["other.example", "notcloud.example"], ["203.0.113.7", "2001:db8:ab::1"]
        ),
    ].flatMap { targets, place, names, addresses in
        let destinations = names.map { ($0, Fixture.named($0)) } + addresses.map { ($0, Fixture.at(Address.any($0))) }
        return targets.flatMap { target in
            destinations.map { Case(target: target, place: place, label: $0.0, destination: $0.1) }
        }
    }

    /// The table of policy-engine §8.2: how an entry of a verdict may be used there, or `nil` for no match.
    static func expected(_ verdict: Verdict, _ place: Place, isListKnown: Bool) -> MatchUse? {
        switch (place, verdict) {
        case (.elsewhere, _): nil
        case (.own, _), (_, .stop): .decides
        case (.underOwn, _) where isListKnown: .decides
        case (_, .hold), (_, .note): .floor
        case (_, .pass): nil
        }
    }

    // MARK: Deciding

    /// The evaluator, and the plain reading, of a policy with one entry and then a later step that stops, or one that
    /// passes.
    struct Asked {
        let evaluator: PolicyEvaluator
        let plain: TableReference

        init(
            _ kind: Kind,
            on target: ScopeEntry.Target,
            laterStops: Bool,
            suffixes: PublicSuffixList = TableFixture.suffixes
        ) throws {
            let compiler = PolicyCompiler(
                registry: TableFixture.registry,
                classes: CarveOutTests.classes,
                suffixes: suffixes
            )
            let policy = SuffixListNotKnownTests.policy(kind, on: target, laterStops: laterStops)
            // What the filter would read: the table's bytes, which the decoder checks.
            let table = try TableDecoder.decode(TableEncoder.encode(
                compiler.compile(policy, sessions: [DecisionCase.session()])
            ))
            evaluator = PolicyEvaluator(table)
            plain = TableReference(table)
        }

        /// The decision on a destination that is not new, which the plain reading must give too.
        func decide(_ destination: FlowDestination, _ label: String) -> Decision {
            let flow = SignalCase.flow(destination, from: .session(DecisionCase.session()))
            let signals = DecisionCase.signals(score: 0)
            let moment = EvaluationMoment(time: DecisionCase.now)
            let decision = evaluator.decide(flow, signals, at: moment)
            let other = plain.decide(flow, signals, at: moment)
            #expect(decision == other, "\(label): \(decision.summary), and by the reference \(other.summary)")
            return decision
        }
    }

    /// Checks how an entry is used. Whether it decided, was a floor or did not match shows in two verdicts: with a
    /// later step that stops, only one that decides keeps its own; with a later one that passes, one that does not
    /// match gives Pass.
    static func check(
        _ use: MatchUse?,
        _ kind: Kind,
        _ destination: FlowDestination,
        _ asked: [Asked],
        _ label: String
    ) {
        let beforeAStop = asked[0].decide(destination, label)
        let beforeAPass = asked[1].decide(destination, label)
        #expect(beforeAStop.verdict == (use == .decides ? kind.verdict : .stop), "\(label), then a Stop")
        #expect(beforeAPass.verdict == (use == nil ? .pass : kind.verdict), "\(label), then a Pass")
    }

    static func both(
        _ kind: Kind,
        on target: ScopeEntry.Target,
        suffixes: PublicSuffixList = TableFixture.suffixes
    ) throws -> [Asked] {
        try [true, false].map { try Asked(kind, on: target, laterStops: $0, suffixes: suffixes) }
    }

    @Test(arguments: Kind.allCases)
    func `an entry covers what is beneath another's domain or block only to tighten`(_ kind: Kind) throws {
        for (which, list) in [("known", TableFixture.suffixes), ("not read", .notRead)] {
            for target in Set(Self.cases.map(\.target)) {
                let asked = try Self.both(kind, on: target, suffixes: list)
                for item in Self.cases where item.target == target {
                    let use = Self.expected(kind.verdict, item.place, isListKnown: which == "known")
                    let label = "\(kind), \(target), \(item.label), list \(which)"
                    Self.check(use, kind, item.destination, asked, label)
                    // A Stop there does not say whose the destination is.
                    if kind.verdict == .stop, use == .decides {
                        let isConfirmed = item.place == .own || item.place == .underOwn && which == "known"
                        #expect(asked[1].decide(item.destination, label).isConfirmed == isConfirmed, "\(label)")
                    }
                }
            }
        }
        #expect(Set(Self.cases.map(\.place)) == Set(Place.allCases))
    }

    // MARK: Several names

    /// Each name is read by the closest domain above it, and the surest of them counts, as for any entry: a flow known
    /// by one name that is the service's and one that is not is the service's by the first.
    @Test(arguments: Kind.allCases)
    func `of several names each is read by its own closest domain`(_ kind: Kind) throws {
        let own = Fixture.name("api.cloud.example")
        let others = "x.models.cloud.example"
        let (ownAddress, othersAddress) = (Address.v4("198.51.100.7"), Address.v4("198.51.100.70"))
        let itsOwn = [
            "another's claimed": Fixture.destination([own, Fixture.name(others, .dnsAnswer)]),
            "another's, at its address": Fixture.destination([Fixture.name(others)], address: ownAddress),
            "its own, at another's address": Fixture.destination([own], address: othersAddress),
        ]
        let beneathAnother = [
            "its own claimed": Fixture.destination([
                Fixture.name(others), Fixture.name("api.cloud.example", .dnsAnswer),
            ]),
            "another's as the server name": Fixture.destination([own, Fixture.name(others, .tlsClientHello)]),
            "both another's": Fixture.destination([Fixture.name(others)], address: othersAddress),
        ]
        for target in [Self.cloud, .category(.modelProviders)] {
            let asked = try Self.both(kind, on: target)
            for (cases, place) in [(itsOwn, Place.own), (beneathAnother, .beneathAnother)] {
                let use = Self.expected(kind.verdict, place, isListKnown: true)
                for (label, destination) in cases {
                    Self.check(use, kind, destination, asked, "\(kind), \(target), \(label)")
                }
            }
        }
    }

    // MARK: What the person named

    /// The person named the domain or the block itself, whosever it is and whatever lies beneath it.
    @Test(arguments: Kind.allCases)
    func `an entry on a domain or a block covers all beneath it, whosever that is`(_ kind: Kind) throws {
        let entries: [(target: ScopeEntry.Target, destinations: [FlowDestination])] = [
            (
                .domain(Fixture.domain("cloud.example")),
                ["cloud.example", "x.models.cloud.example", "customer.pages.cloud.example"].map(Fixture.named)
            ),
            (
                .range(Address.range("198.51.100.0/24")),
                ["198.51.100.7", "198.51.100.70"].map { Fixture.at(Address.v4($0)) }
            ),
        ]
        for (target, destinations) in entries {
            let asked = try Self.both(kind, on: target)
            for destination in destinations {
                Self.check(.decides, kind, destination, asked, "\(kind), \(target), \(destination)")
            }
        }
    }
}
