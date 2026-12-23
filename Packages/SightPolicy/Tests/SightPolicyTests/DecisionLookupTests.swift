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

    /// How many parts the flow's name has before `deep.example`.
    static let depth = 60

    /// The domain so many parts above `deep.example`, which the flow's name is for `depth`.
    static func name(_ parts: Int) -> String {
        String(repeating: "a.", count: parts) + "deep.example"
    }

    static let site = Fixture.named(name(depth))

    /// Domains the flow's name is not under: with none or some the entries are looked up among the flow's names, with
    /// many the names among the entries.
    static let fillers = [0, 100, 600]

    static func filler(_ count: Int) -> [ScopeEntry] {
        (0 ..< count).map { ScopeEntry(.domain(Fixture.domain("other-\($0).example"))) }
    }

    /// The decision on the flow under one Never list, in a table that names every domain above the flow's name, on a
    /// port that the flow does not go to.
    static func decide(never: [ScopeEntry], grants: [Grant] = [], compiler: PolicyCompiler) throws -> Decision {
        var scope = Case.scope(alwaysAsk: grants.isEmpty ? [] : [.anywhere], onNew: .note)
        scope.never = never
        scope.mayReach = (0 ... depth).map { ScopeEntry(.domain(Fixture.domain(name($0))), ports: PortRange(22)) }
        let evaluator = try PolicyEvaluator(compiler.compile(
            Case.policy(scopes: [scope], grants: grants),
            sessions: [Case.session()]
        ))
        #expect(evaluator.keys(of: site).names.keys.count == depth + 1)
        let flow = SignalCase.flow(site, from: .session(Case.session()))
        return evaluator.decide(
            flow,
            evaluator.signals(for: flow, facts: SignalCase.quiet),
            at: EvaluationMoment(time: Case.now)
        )
    }

    /// The faults: a name is lost where many are held, or is taken for another.
    @Test(arguments: fillers) func `a Never on any domain above a long name stops, and on no other`(
        _ filler: Int
    ) throws {
        for parts in 0 ... Self.depth {
            let domain = Fixture.domain(Self.name(parts))
            let targets: [(ScopeEntry.Target, Bool)] = [(.domain(domain), true), (.host(domain), parts == Self.depth)]
            for (target, isStopped) in targets {
                let never = Self.filler(filler) + [ScopeEntry(target)]
                let decision = try Self.decide(never: never, compiler: TableFixture.compiler)
                #expect((decision.reason == .never) == isStopped, "\(target), \(parts): \(decision.summary)")
            }
        }
        for other in ["b.deep.example", "b." + Self.name(30), "a." + Self.name(Self.depth)] {
            let never = Self.filler(filler) + [ScopeEntry(.domain(Fixture.domain(other)))]
            #expect(try Self.decide(never: never, compiler: TableFixture.compiler).reason != .never, "\(other)")
        }
    }

    /// Each domain above the flow's name is of a service of its own, so the flow belongs to more services than are
    /// only searched.
    @Test func `a Never on any of many services a flow belongs to stops, and on no other`() throws {
        let services = try (0 ... Self.depth).map {
            try DestinationClassesTests.service("deep-\($0)", domains: [Self.name($0)])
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

    /// The fault: a grant on a domain above the flow's name counts, or one on the name itself does not.
    @Test func `a grant covers a flow of a long name only by that whole name`() throws {
        for parts in [0, 1, 31, Self.depth - 1, Self.depth] {
            let grant = Case.grant(Self.name(parts), for: .actor(Fixture.agentActor))
            let decision = try Self.decide(never: [], grants: [grant], compiler: TableFixture.compiler)
            #expect((decision.reason == .grant) == (parts == Self.depth), "\(parts): \(decision.summary)")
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
