// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The system gives a flow one name of its own and a TLS handshake names one server. A flow given a second name by
/// either keeps the first, says so, and is let through by none of its names (policy-engine §3.1, §8.6).
@Suite("A second name")
struct SecondNameTests {
    typealias Names = ContradictedNameTests

    static let expansion = NameBindingTests.expansion

    /// Flows given a second name, with the names each keeps.
    static let given: [(names: [ObservedHostName], kept: [ObservedHostName])] = [
        ([Names.own("a.example"), Names.own("b.example")], [Names.own("a.example")]),
        ([Names.own("b.example"), Names.own("a.example")], [Names.own("b.example")]),
        // A name above it or under it is another name.
        ([Names.own("a.example"), Names.own("x.a.example")], [Names.own("a.example")]),
        (
            [Names.own("a.example"), Names.server("a.example"), Names.server("b.example")],
            [Names.own("a.example"), Names.server("a.example")]
        ),
        (
            [Names.own("a.example"), Names.own("b.example"), Names.server("a.example")],
            [Names.own("a.example"), Names.server("a.example")]
        ),
    ]

    @Test func `one name is kept from the flow itself and one from the handshake, and a second is counted`() {
        #expect(NameSource.allCases.map(FlowDestination.mostNames(from:)) == [1, 16, 1])
        for (names, kept) in Self.given {
            let destination = Fixture.destination(names)
            #expect(destination.names == kept)
            #expect(destination.secondNamesLeftOut == 1 && destination.namesLeftOut == 1)
        }
        let many = Fixture.destination((0 ..< 1000).map { Names.own("n\($0).example") })
        #expect(many.names.count == 1 && many.secondNamesLeftOut == 999 && many.namesLeftOut == 999)
        // A DNS answer past the most is left out, and is no second name.
        let answers = Fixture.destination((0 ..< 20).map { Fixture.name("n\($0).example", .dnsAnswer) })
        #expect(answers.namesLeftOut == 4 && answers.secondNamesLeftOut == 0)
    }

    @Test func `the same name again, or text that is no name, is no second name`() {
        let same: [[ObservedHostName]] = [
            [Names.own("a.example"), Names.own("a.example")],
            [Names.own("a.example"), Names.own("A.Example.")],
            [Names.own("a.example"), Names.server("a.example"), Names.server("A.EXAMPLE")],
        ]
        for names in same {
            let destination = Fixture.destination(names)
            #expect(destination.namesLeftOut == 0 && destination.secondNamesLeftOut == 0)
            #expect(Names.loosens("a.example", destination))
        }
        let junk = Fixture.destination([Names.own("a.example"), Names.own("203.0.113.7"), Names.own("")])
        #expect(junk.namesLeftOut == 2 && junk.secondNamesLeftOut == 0)
        #expect(Names.loosens("a.example", junk))
    }

    @Test func `with a second name no name lets the flow through, and its address still does`() {
        for (names, kept) in Self.given {
            let destination = Fixture.destination(names, address: Address.v4("203.0.113.7"))
            for name in ["a.example", "b.example", "x.a.example"] {
                #expect(!Names.loosens(name, destination), "\(names)")
            }
            // The name kept still stops, and holds or notes at the least.
            let entry = ScopeEntry(.host(Fixture.domain(kept[0].name.untrusted)))
            let uses = Verdict.allCases.map {
                entry.use(for: destination, verdict: $0, agent: nil, expansion: Self.expansion)
            }
            for (verdict, use) in zip(Verdict.allCases, uses) {
                #expect(use == (verdict == .pass ? nil : verdict == .stop ? .decides : .floor), "\(names), \(verdict)")
            }
            let block = ScopeEntry(.range(Address.range("203.0.113.0/24")))
            #expect(block.use(for: destination, verdict: .pass, agent: nil, expansion: Self.expansion) == .decides)
        }
    }

    /// The limit of keeping one: what an entry says of the name left out is not met. No provider gives a flow two, and
    /// one that did is counted in `secondNamesLeftOut`, for whoever shows the flow.
    @Test func `a Never on the second name is not met, and the flow says that it was given one`() {
        let never = ScopeEntry(.host(Fixture.domain("b.example")))
        for source in [NameSource.flow, .tlsClientHello] {
            let destination = Fixture.destination(["a.example", "b.example"].map { Fixture.name($0, source) })
            #expect(never.use(for: destination, verdict: .stop, agent: nil, expansion: Self.expansion) == nil)
            #expect(destination.secondNamesLeftOut == 1)
        }
    }

    /// All that the limit costs: what is said of the second name alone is lost, whoever says it. The flow goes to the
    /// code host's address by the code host's name, which the agent has reached, and is given a name nobody knows.
    @Test func `a Never, a rule, an Always ask and newness are all lost with the second name`() {
        typealias Case = DecisionCase
        let host = Case.host("new.example")
        let names = [Names.own("code.example"), Names.own("new.example")]
        let given = Fixture.destination(names, address: SignalCase.atCodeHost)
        let alone = Fixture.destination([names[1]], address: SignalCase.atCodeHost)
        let reached: Set = [SignalCase.service("example-code-host")]
        let history = DestinationHistory(
            byActor: [Fixture.agentActor: reached], onThisMac: reached, usualUpload: [:]
        )
        func scope(never: [ScopeEntry.Target] = [], alwaysAsk: [ScopeEntry.Target] = []) -> Scope {
            Case.scope(never: never, alwaysAsk: alwaysAsk, mayReach: [.anywhere], onNew: .note)
        }
        let rules = [Verdict.stop, .hold, .note].map { verdict in
            Case.policy(scopes: [scope()], rules: [Case.rule(host, verdict)])
        }
        let said: [(policy: Policy, reason: ReasonCode)] = [
            (Case.policy(scopes: [scope(never: [host])]), .never),
            (Case.policy(scopes: [scope(alwaysAsk: [host])]), .alwaysAsk),
            (Case.policy(scopes: [scope()]), .inScopeNew),
        ] + rules.map { ($0, .rule) }
        for (policy, reason) in said {
            #expect(Case.decide(alone, under: policy, history: history).reason == reason)
            let decision = Case.decide(given, under: policy, history: history)
            #expect(decision.answer == Case.Answer(verdict: .pass, reason: .inScope), "\(reason): \(decision.summary)")
        }
        let table = SignalCase.table(agent: reached, mac: reached)
        let (heard, missed) = (SignalCase.signals(alone, in: table), SignalCase.signals(given, in: table))
        #expect(heard.newForActor == .new && heard.unrecognized == .noService)
        #expect(missed.newForActor == .notNew && missed.unrecognized == nil)
    }

    /// Both keep one name and leave one out, and only the second may be let through by it.
    @Test func `a flow given a second name is not equal to one given text that is no name`() {
        let second = Fixture.destination([Names.own("a.example"), Names.own("b.example")])
        let text = Fixture.destination([Names.own("a.example"), Names.own("203.0.113.7")])
        #expect(second.names == text.names && second.namesLeftOut == text.namesLeftOut)
        #expect(second != text)
        #expect(!Names.loosens("a.example", second) && Names.loosens("a.example", text))
    }

    @Test func `a stored flow keeps its count of second names, and lets no more through`() throws {
        for (names, _) in Self.given {
            let destination = Fixture.destination(names)
            let decoded = try Coding.throughJSON(destination)
            #expect(decoded == destination && decoded.secondNamesLeftOut == 1)
            #expect(!Names.loosens("a.example", decoded) && !Names.loosens("b.example", decoded))
        }
        let one = Fixture.destination([Names.own("a.example")])
        #expect(one != Fixture.destination([Names.own("a.example"), Names.own("b.example")]))
        // Written with two names, it is read as a flow given two.
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(one)) as? [String: Any])
        func read(_ change: (inout [String: Any]) throws -> Void) throws -> FlowDestination {
            var changed = object
            try change(&changed)
            return try JSONDecoder().decode(
                FlowDestination.self,
                from: JSONSerialization.data(withJSONObject: changed)
            )
        }
        let two = try read { object in
            let names = JSONEncoder()
            object["names"] = try JSONSerialization.jsonObject(
                with: names.encode([Names.own("a.example"), Names.own("b.example")])
            )
        }
        #expect(two.secondNamesLeftOut == 1 && !Names.loosens("a.example", two))
        // Second names are among those left out, and no count is negative.
        #expect(throws: (any Error).self) { try read { $0["secondNamesLeftOut"] = 1 } }
        #expect(throws: (any Error).self) { try read { $0["secondNamesLeftOut"] = -1 } }
        let most = try read { object in
            object["namesLeftOut"] = Int.max
            object["secondNamesLeftOut"] = Int.max
        }
        #expect(most.secondNamesLeftOut == Int.max)
    }

    @Test func `over random tables a second name never lets more through`() throws {
        var compared = 0
        var tightened = 0
        try DecisionPropertyTests.eachDecision(300) { drawn, asked, _, decision in
            let known = asked.flow.destination
            guard known.secondNamesLeftOut == 0,
                  let first = known.names.first(where: { FlowDestination.mostNames(from: $0.source) == 1 })
            else { return }
            var given = asked
            given.flow.destination = FlowDestination(
                names: known.names + [Fixture.name(RandomInputs.name(&drawn.random), first.source)],
                remote: known.remote,
                direction: known.direction
            )
            guard given.flow.destination.secondNamesLeftOut == 1 else { return }
            let second = DecisionLooseningTests.decide(drawn.evaluator, given)
            #expect(
                !DecisionLooseningTests.isLooser(second, than: decision),
                "seed \(drawn.seed): \(decision.summary) became \(second.summary): \(given.flow)"
            )
            compared += 1
            tightened += DecisionLooseningTests.isLooser(decision, than: second) ? 1 : 0
        }
        #expect(compared > 0 && tightened > 0)
    }
}
