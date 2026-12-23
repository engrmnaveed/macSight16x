// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// A name tied to the address loses its power to loosen on a flow whose server name differs from it (decision #61 c),
/// and keeps its power to tighten (policy-engine §3.1, §4).
@Suite("A name its server name contradicts")
struct ContradictedNameTests {
    typealias Case = SignalCase

    static func own(_ text: String) -> ObservedHostName {
        Fixture.name(text, .flow)
    }

    static func server(_ text: String) -> ObservedHostName {
        Fixture.name(text, .tlsClientHello)
    }

    /// Whether each name may still loosen, for an entry on that exact host.
    static func loosens(_ text: String, _ destination: FlowDestination) -> Bool {
        let entry = ScopeEntry(.host(Fixture.domain(text)))
        return entry.match(destination, effect: .loosens, agent: nil, expansion: NameBindingTests.expansion) != nil
    }

    // MARK: Matching

    @Test func `only a server name that is a name and differs takes the power away, from the names it is not`() {
        let kept: [[ObservedHostName]] = [
            [Self.own("a.example")],
            [Self.own("a.example"), Self.server("a.example")],
            // Read by the one rule for names: letters in any case, and one final dot.
            [Self.own("a.example"), Self.server("A.Example.")],
            // Text that is no name says nothing, and a DNS answer is no server name.
            [Self.own("a.example"), Self.server("203.0.113.7"), Self.server("")],
            [Self.own("a.example"), Fixture.name("b.example", .dnsAnswer)],
        ]
        for names in kept {
            #expect(Self.loosens("a.example", Fixture.destination(names)))
        }
        let taken: [[ObservedHostName]] = [
            [Self.own("a.example"), Self.server("b.example")],
            [Self.server("b.example"), Self.own("a.example")],
            // A name above it or under it is another name.
            [Self.own("a.example"), Self.server("x.a.example")],
            [Self.own("a.example"), Self.server("example.example")],
            // Every server name must be it.
            [Self.own("a.example"), Self.server("a.example"), Self.server("b.example")],
        ]
        for names in taken {
            #expect(!Self.loosens("a.example", Fixture.destination(names)))
            // Nor does the server name gain any.
            #expect(!Self.loosens("b.example", Fixture.destination(names)))
        }
        // Of two names tied to the address, the one the server name is keeps its power.
        let two = Fixture.destination([Self.own("a.example"), Self.own("b.example"), Self.server("b.example")])
        #expect(!Self.loosens("a.example", two) && Self.loosens("b.example", two))
    }

    @Test func `it still stops, and holds or notes at the least`() {
        let destination = Fixture.destination([Self.own("a.example"), Self.server("b.example")])
        let entry = ScopeEntry(.host(Fixture.domain("a.example")))
        let uses = Verdict.allCases.map { verdict in
            entry.use(for: destination, verdict: verdict, agent: nil, expansion: NameBindingTests.expansion)
        }
        for (verdict, use) in zip(Verdict.allCases, uses) {
            #expect(use == (verdict == .pass ? nil : verdict == .stop ? .decides : .floor), "\(verdict)")
        }
    }

    @Test func `a stored flow is read the same way again`() throws {
        let destination = Fixture.destination([Self.own("a.example"), Self.server("b.example")])
        let decoded = try Coding.throughJSON(destination)
        #expect(decoded == destination && !Self.loosens("a.example", decoded))
        #expect(decoded.contradictedNames == destination.contradictedNames && decoded.contradictedNames.count == 1)
    }

    // MARK: Decisions

    @Test func `another server name takes a flow out of a scope, a rule that passes and a grant by its own name`() {
        let own = Fixture.destination([Self.own("some.example")])
        let other = Fixture.destination([Self.own("some.example"), Self.server("tenant.example")])
        let scope = DecisionCase.policy(scopes: [DecisionCase.scope(mayReach: [DecisionCase.host("some.example")])])
        #expect(DecisionCase.decide(own, under: scope).answer == .init(verdict: .pass, reason: .inScope))
        #expect(DecisionCase.decide(other, under: scope).answer == .init(verdict: .hold, reason: .scored))
        let rule = DecisionCase.policy(rules: [DecisionCase.rule(DecisionCase.host("some.example"), .pass)])
        #expect(DecisionCase.decide(own, under: rule).answer == .init(verdict: .pass, reason: .rule))
        #expect(DecisionCase.decide(other, under: rule).reason != .rule)
    }

    // MARK: Signals

    /// A table in which the agent and the Mac reached one name and one address.
    static let table = Case.table(
        agent: [Case.name("reached.example"), .address(Case.elsewhere)],
        mac: [Case.name("reached.example"), .address(Case.elsewhere)]
    )

    static func newness(_ names: [ObservedHostName], at address: InternetAddress?) -> [Newness] {
        let signals = Case.signals(Fixture.destination(names, address: address), in: table)
        return [signals.newForActor, signals.newForMac]
    }

    @Test func `newness needs the address too, and a name nothing reached stays new`() {
        let other = Address.v4("203.0.113.8")
        let own = [Self.own("reached.example")]
        let contradicted = own + [Self.server("else.example")]
        #expect(Self.newness(own, at: other) == [.notNew, .notNew])
        #expect(Self.newness(contradicted, at: other) == [.new, .new])
        #expect(Self.newness(contradicted, at: Case.elsewhere) == [.notNew, .notNew])
        // With no address nothing vouches for it.
        #expect(Self.newness(contradicted, at: nil) == [.notKnown, .notKnown])
        // A program that opens a new site at an address already reached cannot make it look reached by naming another.
        for address in [Case.elsewhere, other, nil] {
            for server in ["reached.example", "else.example"] {
                #expect(Self.newness([Self.own("new.example"), Self.server(server)], at: address) == [.new, .new])
            }
        }
    }

    @Test func `the score of a new site at an address already reached is no lower for naming another`() {
        let own = Case.signals(Fixture.destination([Self.own("new.example")], address: Case.elsewhere), in: Self.table)
        #expect(own.score == 6)
        let names = [Self.own("new.example"), Self.server("reached.example")]
        let contradicted = Case.signals(Fixture.destination(names, address: Case.elsewhere), in: Self.table)
        // It is counted as an address with no name as well: 2 + 2 + 1 + 2 + 1.
        #expect(contradicted.score == 8 && contradicted.bareAddress == .onlyClaimedNames)
    }

    @Test func `a service lowers, recognizes and excuses a port only where the address is its own too`() {
        func signals(_ name: String, at address: InternetAddress?, port: UInt16 = 22) -> FlowSignals {
            Case.signals(Fixture.destination(
                [Self.own(name), Self.server("tenant.example")],
                address: address,
                port: port
            ))
        }
        let whole = signals("code.example", at: Case.atCodeHost)
        #expect(whole.lowering == .codeHosting && whole.unrecognized == nil && whole.unusualPort == nil)
        let elsewhere = signals("code.example", at: Case.elsewhere)
        #expect(elsewhere.lowering == nil && elsewhere.unrecognized == .ownerNotCertain && elsewhere.unusualPort == 22)
        let otherName = signals("else.example", at: Case.atCodeHost)
        #expect(otherName.lowering == nil && otherName.unrecognized == .ownerNotCertain && otherName.unusualPort == 22)
        // With no address: nothing vouches for the service, and a name of none is still not recognized.
        let nowhere = signals("code.example", at: nil)
        #expect(nowhere.lowering == nil && nowhere.unrecognized == nil)
        #expect(signals("else.example", at: nil).unrecognized == .noService)
        // What only raises the score counts by any name.
        #expect(signals("paste.example", at: nil).movesDataOut)
    }

    // MARK: Over random tables

    @Test func `a contradicted name loosens nothing: without it the verdict is no stricter`() throws {
        var contradicted = 0
        var tightened = 0
        try DecisionPropertyTests.eachDecision(300) { drawn, asked, _, _ in
            let known = asked.flow.destination
            let server = Fixture.name(RandomInputs.name(&drawn.random), .tlsClientHello)
            var claiming = asked
            claiming.flow.destination = FlowDestination(
                names: known.names + [server],
                remote: known.remote,
                direction: known.direction
            )
            let differing = claiming.flow.destination.contradictedNames
            guard !differing.isEmpty else { return }
            var without = claiming
            without.flow.destination = FlowDestination(
                names: claiming.flow.destination.names.filter { name in
                    name.source != .flow || !(HostName(name.name).map(differing.contains) ?? false)
                },
                remote: known.remote,
                direction: known.direction
            )
            let with = DecisionLooseningTests.decide(drawn.evaluator, claiming)
            let bare = DecisionLooseningTests.decide(drawn.evaluator, without)
            #expect(
                !DecisionLooseningTests.isLooser(with, than: bare),
                "seed \(drawn.seed): \(bare.summary) without it, \(with.summary) with: \(claiming.flow)"
            )
            contradicted += 1
            tightened += DecisionLooseningTests.isLooser(bare, than: with) ? 1 : 0
        }
        #expect(contradicted > 0 && tightened > 0)
    }
}
