// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Hosts of more labels than a list can name (`HostName.maximumListedLabels`; policy-engine §3.1). Whoever runs a
/// domain chooses how long the names under it are, so a longer name must never slip past what is said of the domain,
/// and never be let through as if it were a shorter one.
@Suite("Names of more labels than a list holds")
struct LongNameTests {
    typealias Case = DecisionCase

    static let most = HostName.maximumListedLabels

    /// A name of so many labels, two at least, under every shorter one: with 127, all the labels and bytes a host
    /// name can have.
    static func name(_ labels: Int) -> String {
        String(repeating: "a.", count: labels - 2) + "x.y"
    }

    static func listed(_ labels: Int) -> DomainName {
        Fixture.domain(name(labels))
    }

    /// Longer names than a list holds, from the shortest to the longest there is.
    static let longer = [most + 1, most + 2, 64, HostName.maximumLabels]

    static func decide(
        _ labels: Int,
        under policy: Policy,
        source: NameSource = .flow,
        compiler: PolicyCompiler = TableFixture.compiler
    ) throws -> Decision {
        let evaluator = try PolicyEvaluator(compiler.compile(policy, sessions: [Case.session()]))
        let destination = Fixture.destination([Fixture.name(name(labels), source)], address: SignalCase.elsewhere)
        let flow = SignalCase.flow(destination, from: .session(Case.session()))
        let signals = evaluator.signals(for: flow, facts: SignalCase.quiet)
        return evaluator.decide(flow, signals, at: EvaluationMoment(time: Case.now))
    }

    @Test func `the longest name here is the longest there is`() throws {
        let longest = try #require(HostName(ObservedString(Self.name(HostName.maximumLabels))))
        #expect(longest.labelCount == 127 && longest.untrustedBytes.count == HostName.maximumBytes)
        #expect(Self.most == 16)
    }

    // MARK: What stops

    /// The fault: a name with enough labels before a domain goes past a Never on it.
    @Test func `a Never on a domain stops every name under it, of up to 127 labels`() throws {
        for domain in [2, 3, Self.most - 1, Self.most] {
            let policy = Case.policy(scopes: [Case.scope(never: [.domain(Self.listed(domain))], onNew: .note)])
            for labels in domain ... HostName.maximumLabels {
                let decision = try Self.decide(labels, under: policy)
                #expect(decision.reason == .never, "\(labels) under \(domain): \(decision.summary)")
            }
        }
    }

    @Test(arguments: longer, [NameSource.flow, .tlsClientHello, .dnsAnswer])
    func `a Stop rule on a domain or a service stops a longer name, a claimed one too`(
        _ labels: Int,
        source: NameSource
    ) throws {
        let service = try DestinationClassesTests.service("deep", domains: [Self.name(Self.most)])
        let compiler = try PolicyCompiler(
            registry: TableFixture.registry,
            classes: DestinationClasses(identity: TableFixture.identity, services: [service]),
            suffixes: TableFixture.suffixes
        )
        for target in [ScopeEntry.Target.domain(Self.listed(Self.most)), .service(service.key)] {
            let policy = Case.policy(scopes: [Case.scope(onNew: .note)], rules: [Case.rule(target, .stop)])
            let decision = try Self.decide(labels, under: policy, source: source, compiler: compiler)
            #expect(decision.reason == .rule && decision.verdict == .stop, "\(target): \(decision.summary)")
        }
    }

    // MARK: What lets through

    @Test(arguments: longer) func `a longer name is let through by a domain above it, and by no exact host`(
        _ labels: Int
    ) throws {
        let grant = Case.grant(Self.name(Self.most))
        for (target, isReached) in [
            (ScopeEntry.Target.domain(Self.listed(Self.most)), true), (.host(Self.listed(Self.most)), false),
        ] {
            let scope = Case.scope(mayReach: [target], onNew: .hold)
            #expect(try Self.decide(Self.most, under: Case.policy(scopes: [scope])).verdict == .pass)
            let decision = try Self.decide(labels, under: Case.policy(scopes: [scope]))
            #expect((decision.verdict == .pass) == isReached, "\(target): \(decision.summary)")
        }
        let policy = Case.policy(scopes: [Case.scope(alwaysAsk: [.anywhere])], grants: [grant])
        #expect(try Self.decide(Self.most, under: policy).reason == .grant)
        #expect(try Self.decide(labels, under: policy).reason == .alwaysAsk)
    }

    /// The registry's own reader takes a longer model host. No entry can hold it, so it lets nothing through.
    @Test func `a model host of more labels is no part of the agent's own model provider`() throws {
        for (labels, isReached) in [(Self.most, true), (Self.most + 1, false)] {
            let file = OneHostNameDifferentialTests.registryFile(modelHost: Self.name(labels))
            let compiler = try PolicyCompiler(
                registry: AgentRegistry(decoding: file),
                classes: TableFixture.classes,
                suffixes: TableFixture.suffixes
            )
            let scope = Case.scope(mayReach: [.ownModelProvider], onNew: .hold)
            let decision = try Self.decide(labels, under: Case.policy(scopes: [scope]), compiler: compiler)
            #expect((decision.verdict == .pass) == isReached, "\(labels): \(decision.summary)")
        }
    }

    // MARK: What was reached

    /// On a domain that many customers share, the exact host is what is kept.
    @Test func `a longer host is new each time, unless its registrable domain is what is kept`() throws {
        let classes = try DestinationClasses(identity: TableFixture.identity, services: [
            TableFixture.service("pages", "web-hosting", domains: [], shared: ["x.y"]),
        ])
        for (labels, isKept) in [(Self.most, true)] + Self.longer.map({ ($0, false) }) {
            let name = Self.name(labels)
            let shared = try TableHistorySharedDomainTests.table([name], classes: classes)
            #expect(shared.knownNames.count == (isKept ? 2 : 0), "\(labels)")
            let newness = SignalCase.signals(Fixture.named(name), in: shared).newForActor
            #expect(newness == (isKept ? .notNew : .new), "\(labels)")
            let plain = try TableHistorySharedDomainTests.table([name])
            #expect(SignalCase.signals(Fixture.named(name), in: plain).newForActor == .notNew, "\(labels)")
        }
    }

    /// A longer host may have been reached before with no record of it, so nothing may say that it is new.
    @Test func `no sentence may call a longer host new, whether its name is bound or contradicted`() {
        let asked = Fixture.name("api.elsewhere.example", .tlsClientHello)
        for (labels, isWhole) in [(Self.most, true)] + Self.longer.map({ ($0, false) }) {
            let name = Fixture.name(Self.name(labels))
            for names in [[name], [Fixture.name("code.example"), name], [name, asked]] {
                let signals = SignalCase.signals(Fixture.destination(names))
                #expect(signals.historyIsWhole == isWhole, "\(labels), \(names.count) names")
            }
            // A name the program only claimed is not read for that.
            let claimed = Fixture.destination([Fixture.name(Self.name(labels), .dnsAnswer)])
            #expect(SignalCase.signals(claimed).historyIsWhole, "\(labels)")
        }
    }
}
