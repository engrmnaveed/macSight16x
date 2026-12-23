// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// How entries are found for a flow with more names than are only searched, and in a table with every length of block.
/// As in `DecisionListTests`, an entry that is there and is not found lets through what the person said never to.
@Suite("Decisions: many names and many lengths")
struct DecisionLookupTests {
    typealias Case = DecisionCase

    /// How many labels each of the flow's names has before `deep.example`: as many as a list can hold.
    static let depth = HostName.maximumListedLabels - 2

    /// The label that each of the flow's names repeats.
    static let labels = ["a", "b", "c"]

    /// The domain so many labels under `deep.example`, which one of the flow's names is for `depth`.
    static func name(_ count: Int, of label: String = "a") -> String {
        String(repeating: label + ".", count: count) + "deep.example"
    }

    /// Every domain the flow's names are, or are under: more than are only searched.
    static let domains = [name(0)] + labels.flatMap { label in (1 ... depth).map { name($0, of: label) } }

    /// The flow's own name first, then those that DNS answers gave.
    static let names = labels.map { name(depth, of: $0) }
    static let site = Fixture.destination(names.enumerated().map { Fixture.name($1, $0 == 0 ? .flow : .dnsAnswer) })

    /// Domains the flow's name is not under: with none or some the entries are looked up among the flow's names, with
    /// many the names among the entries.
    static let fillers = [0, 100, 600]

    static func filler(_ count: Int) -> [ScopeEntry] {
        (0 ..< count).map { ScopeEntry(.domain(Fixture.domain("other-\($0).example"))) }
    }

    /// The decision on the flow under one Never list, in a table that names every domain above the flow's name, on a
    /// port that the flow does not go to.
    static func decide(
        never: [ScopeEntry] = [],
        rules: [Rule] = [],
        grants: [Grant] = [],
        compiler: PolicyCompiler = TableFixture.compiler
    ) throws -> Decision {
        var scope = Case.scope(alwaysAsk: grants.isEmpty ? [] : [.anywhere], onNew: .note)
        scope.never = never
        scope.mayReach = domains.map { ScopeEntry(.domain(Fixture.domain($0)), ports: PortRange(22)) }
        let evaluator = try PolicyEvaluator(compiler.compile(
            Case.policy(scopes: [scope], rules: rules, grants: grants),
            sessions: [Case.session()]
        ))
        #expect(evaluator.keys(of: site).names.keys.count == domains.count && domains.count > KeyTable.few)
        let flow = SignalCase.flow(site, from: .session(Case.session()))
        return evaluator.decide(
            flow,
            evaluator.signals(for: flow, facts: SignalCase.quiet),
            at: EvaluationMoment(time: Case.now)
        )
    }

    /// Each domain the flow's names are or are under, as an entry on the domain and as one on the host alone, and
    /// whether the flow goes there by it. The last four are domains beside them.
    static let targets: [(target: ScopeEntry.Target, isFlows: Bool)] = {
        let given = domains.map { name in (name: Fixture.domain(name), isHost: names.contains(name)) }
        let beside = ["d.deep.example", "d." + name(7), "b." + name(1), "a." + name(1, of: "b")]
        return given.map { (.domain($0.name), true) } + given.map { (.host($0.name), $0.isHost) }
            + beside.map { (.domain(Fixture.domain($0)), false) }
    }()

    /// The faults: a name is lost where many are held, or is taken for another.
    @Test(arguments: fillers) func `a Never on any domain above a long name stops, and on no other`(
        _ filler: Int
    ) throws {
        for (target, isStopped) in Self.targets {
            let decision = try Self.decide(never: Self.filler(filler) + [ScopeEntry(target)])
            #expect((decision.reason == .never) == isStopped, "\(target): \(decision.summary)")
        }
    }

    /// The rules for everyone on a host or a domain are not gone through: they are looked up by each of the flow's
    /// names. The fault: only by the first of them.
    @Test func `a Stop for everyone on any domain above a long name stops, and on no other`() throws {
        for (target, isStopped) in Self.targets {
            let decision = try Self.decide(rules: [Case.rule(target, .stop)])
            #expect((decision.reason == .rule) == isStopped, "\(target): \(decision.summary)")
            #expect((decision.verdict == .stop) == isStopped, "\(target): \(decision.summary)")
        }
    }

    /// Each domain above the flow's name is of a service of its own, so the flow belongs to more services than are
    /// only searched.
    @Test func `a Never on any of many services a flow belongs to stops, and on no other`() throws {
        let services = try Self.domains.enumerated().map {
            try DestinationClassesTests.service("deep-\($0)", domains: [$1])
        } + [DestinationClassesTests.service("elsewhere", domains: ["elsewhere.example"])]
        let compiler = try PolicyCompiler(
            registry: TableFixture.registry,
            classes: DestinationClasses(identity: TableFixture.identity, services: services),
            suffixes: TableFixture.suffixes
        )
        for service in services {
            let decision = try Self.decide(never: [ScopeEntry(.service(service.key))], compiler: compiler)
            let isStopped = service.key.rawValue != "elsewhere"
            #expect((decision.reason == .never) == isStopped, "\(service.key.rawValue): \(decision.summary)")
        }
    }

    /// The fault: a grant on a domain above the flow's name or on a name DNS answers gave counts, or one on the flow's
    /// name itself does not.
    @Test func `a grant covers a flow of many names only by the flow's own whole name`() throws {
        for name in Self.domains {
            let grant = Case.grant(name, for: .actor(Fixture.agentActor))
            let decision = try Self.decide(grants: [grant])
            #expect((decision.reason == .grant) == (name == Self.names[0]), "\(name): \(decision.summary)")
        }
    }

    /// The table holds a block of every length, so a list is searched for each of them only if it is long. One entry
    /// fewer and it is read through; both must find a block of any length.
    @Test func `a block of any length is found in a list just short enough to be read and in one searched`() {
        let address = DecisionListTests.siteV6
        let every = (0 ... 128).map { ScopeEntry(DecisionListTests.block(address, $0), ports: PortRange(22)) }
        let most = PolicyEvaluator.fewEntries + 1 ... 129 * 8 + 1
        #expect(!PolicyEvaluator.isSearched(most.upperBound - 1, forLengths: 129))
        #expect(PolicyEvaluator.isSearched(most.upperBound, forLengths: 129))
        for count in [most.lowerBound, most.upperBound - 1, most.upperBound] {
            let fillers = (1 ..< count).map {
                ScopeEntry(.address(.ipv6(high: 0x2001_0DB8_0001 << 16, low: UInt64($0))))
            }
            for length in [0, 1, 47, 64, 127, 128] as [UInt8] {
                var scope = Case.scope(onNew: .note)
                scope.mayReach = every
                scope.never = fillers + [ScopeEntry(DecisionListTests.block(address, length))]
                let evaluator = Case.evaluator(Case.policy(scopes: [scope]))
                #expect(evaluator.index.entries.lengths(.ipv6).count == 129)
                let site = Fixture.destination([], address: address)
                let flow = SignalCase.flow(site, from: .session(Case.session()))
                let signals = evaluator.signals(for: flow, facts: SignalCase.quiet)
                let decision = evaluator.decide(flow, signals, at: EvaluationMoment(time: Case.now))
                #expect(decision.reason == .never, "/\(length) among \(count): \(decision.summary)")
            }
        }
    }
}
