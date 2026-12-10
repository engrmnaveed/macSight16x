// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightPolicy
import Testing

/// A name the program supplies can make a verdict stricter, never looser (ruling L1), and it never stands in place of
/// a stricter answer (the lead's ruling 1 on the review). The binding table of plan §11.
@Suite("Bound and claimed names")
struct NameBindingTests {
    static let expansion = StandInExpansion()
    static let codeDomain = ScopeEntry(.domain(Fixture.domain("code.example")))

    @Test func `only the flow's own name is bound until its sources say more`() {
        #expect(NameBinding(.flow) == .bound)
        #expect(NameBinding(.dnsAnswer) == .claimed)
        #expect(NameBinding(.tlsClientHello) == .claimed)
    }

    /// Every verdict with every basis: a confirmed match decides; an unconfirmed one decides only a Stop, is a floor
    /// for a Hold, and counts for nothing that lets a flow through.
    @Test(arguments: [
        (Verdict.pass, MatchBasis.confirmed, MatchUse?.some(.decides)),
        (.note, .confirmed, .decides),
        (.hold, .confirmed, .decides),
        (.stop, .confirmed, .decides),
        (.pass, .unconfirmed, nil),
        (.note, .unconfirmed, nil),
        (.hold, .unconfirmed, .floor),
        (.stop, .unconfirmed, .decides),
    ])
    func `a match is used as its basis and its verdict allow`(_ verdict: Verdict, basis: MatchBasis, use: MatchUse?) {
        #expect(MatchUse(verdict: verdict, basis: basis) == use)
    }

    @Test func `an entry's effect follows its verdict`() {
        #expect(Verdict.allCases.map(EntryEffect.init) == [.loosens, .loosens, .tightens, .tightens])
        #expect(ScopeList.allCases.map(\.effect) == [.tightens, .tightens, .loosens])
    }

    /// The names a flow carries, an entry, and its match for an entry that loosens and one that tightens.
    struct Case {
        let what: String
        let names: [ObservedHostName]
        let entry: ScopeEntry
        let loosening: MatchBasis?
        let tightening: MatchBasis?

        init(
            _ what: String,
            _ names: [ObservedHostName],
            _ entry: ScopeEntry,
            _ loosening: MatchBasis?,
            _ tightening: MatchBasis?
        ) {
            self.what = what
            self.names = names
            self.entry = entry
            self.loosening = loosening
            self.tightening = tightening
        }
    }

    static let cases: [Case] = [
        Case("the flow's own name", [Fixture.name("api.code.example", .flow)], codeDomain, .confirmed, .confirmed),
        Case("a DNS answer", [Fixture.name("api.code.example", .dnsAnswer)], codeDomain, nil, .unconfirmed),
        Case("a TLS server name", [Fixture.name("api.code.example", .tlsClientHello)], codeDomain, nil, .unconfirmed),
        Case(
            "a bound name elsewhere and a claimed name in the entry",
            [Fixture.name("docs.example", .flow), Fixture.name("api.code.example", .tlsClientHello)],
            codeDomain, nil, .unconfirmed
        ),
        Case(
            "a bound name in the entry and a claimed name elsewhere",
            [Fixture.name("api.code.example", .flow), Fixture.name("docs.example", .tlsClientHello)],
            codeDomain, .confirmed, .confirmed
        ),
        Case(
            "a claimed name that is no name",
            [Fixture.name("api.code.example:443", .tlsClientHello)],
            codeDomain, nil, nil
        ),
        Case(
            "a claimed name, matched by the address instead",
            [Fixture.name("api.code.example", .tlsClientHello)],
            ScopeEntry(.range(Address.range("192.0.2.0/24"))), .confirmed, .confirmed
        ),
        Case(
            "a claimed name, with a host entry",
            [Fixture.name("api.code.example", .tlsClientHello)],
            ScopeEntry(.host(Fixture.domain("api.code.example"))), nil, .unconfirmed
        ),
        Case(
            "a claimed name, with a category entry",
            [Fixture.name("api.code.example", .tlsClientHello)],
            ScopeEntry(.category(.codeHosting)), nil, .unconfirmed
        ),
        Case(
            "a claimed name, with the agent's model provider",
            [Fixture.name("api.model.example", .tlsClientHello)],
            ScopeEntry(.ownModelProvider), nil, .unconfirmed
        ),
        Case(
            "the second of two DNS answers",
            [Fixture.name("good.example", .dnsAnswer), Fixture.name("api.code.example", .dnsAnswer)],
            codeDomain, nil, .unconfirmed
        ),
        Case(
            "the second of two names from the flow",
            [Fixture.name("good.example", .flow), Fixture.name("api.code.example", .flow)],
            codeDomain, .confirmed, .confirmed
        ),
    ]

    @Test(arguments: 0 ..< cases.count)
    func `a claimed name matches only entries that tighten, and unconfirmed`(_ index: Int) {
        let item = Self.cases[index]
        let destination = Fixture.destination(item.names)
        let loosening = item.entry.match(destination, effect: .loosens, agent: Fixture.agent, expansion: Self.expansion)
        let tightening = item.entry.match(
            destination,
            effect: .tightens,
            agent: Fixture.agent,
            expansion: Self.expansion
        )
        #expect(loosening == item.loosening, "loosens: \(item.what)")
        #expect(tightening == item.tightening, "tightens: \(item.what)")
    }

    @Test func `a server name cannot carry a flow to another address into a scope`() {
        // An agent opens 203.0.113.7 and names a code host in its TLS handshake.
        let destination = Fixture.destination(
            [Fixture.name("api.code.example", .tlsClientHello)],
            address: Address.v4("203.0.113.7")
        )
        let uses = ScopeList.allCases.map {
            Self.codeDomain.use(for: destination, verdict: $0.verdict, agent: Fixture.agent, expansion: Self.expansion)
        }
        #expect(uses == [.decides, .floor, nil])
    }

    /// The review's first reproduction. A Model only scope (anything new is stopped) with Always ask for the host
    /// code.example, and a flow to 203.0.113.7.
    @Test func `a server name in Always ask raises the floor to Hold and leaves the scope's Stop to come`() {
        var scope = Preset.modelOnly.scope(
            id: ScopeID(rawValue: Fixture.id(1)),
            owner: Fixture.agentActor,
            project: nil
        )
        scope.alwaysAsk = [ScopeEntry(.host(Fixture.domain("code.example")))]
        let unnamed = Fixture.destination(address: Address.v4("203.0.113.7"))
        let claimed = Fixture.destination(
            [Fixture.name("code.example", .tlsClientHello)],
            address: Address.v4("203.0.113.7")
        )
        let bound = Fixture.destination([Fixture.name("code.example", .flow)], address: Address.v4("203.0.113.7"))

        // With no name, no list matches, and the scope's setting for something new is Stop.
        #expect(ScopeList.allCases.map { scope.use($0, for: unnamed, expansion: Self.expansion) } == [nil, nil, nil])
        #expect(scope.onNew == .stop)
        // With the name only in the TLS handshake, Always ask is a floor and not the answer, so the Stop still comes.
        #expect(scope.use(.alwaysAsk, for: claimed, expansion: Self.expansion) == .floor)
        #expect(scope.use(.mayReach, for: claimed, expansion: Self.expansion) == nil)
        // With the name bound to the address, Always ask is the answer.
        #expect(scope.use(.alwaysAsk, for: bound, expansion: Self.expansion) == .decides)
    }

    @Test func `a list decides when any of its entries decides, whatever their order`() {
        // Always ask holds a host named only in TLS (a floor) and, after it, the block the flow goes to (an answer).
        var scope = Preset.modelOnly.scope(
            id: ScopeID(rawValue: Fixture.id(2)),
            owner: Fixture.agentActor,
            project: nil
        )
        let host = ScopeEntry(.host(Fixture.domain("code.example")))
        let block = ScopeEntry(.range(Address.range("203.0.113.0/24")))
        let flow = Fixture.destination(
            [Fixture.name("code.example", .tlsClientHello)],
            address: Address.v4("203.0.113.7")
        )
        for order in [[host, block], [block, host]] {
            scope.alwaysAsk = order
            #expect(scope.use(.alwaysAsk, for: flow, expansion: Self.expansion) == .decides)
        }
        scope.alwaysAsk = [host]
        #expect(scope.use(.alwaysAsk, for: flow, expansion: Self.expansion) == .floor)
    }

    /// The review's second reproduction. For one subject, a Hold rule on the host code.example and a Stop rule on
    /// 203.0.113.0/24; the host rule comes first, as the narrower destination.
    @Test func `a server name in a Hold rule does not stand in place of a Stop rule on the address`() {
        let subject = RuleSubject.actor(Fixture.agentActor)
        let hold = Rule(
            id: RuleID(rawValue: Fixture.id(1)),
            subject: subject,
            destination: ScopeEntry(.host(Fixture.domain("code.example"))),
            verdict: .hold
        )
        let stop = Rule(
            id: RuleID(rawValue: Fixture.id(2)),
            subject: subject,
            destination: ScopeEntry(.range(Address.range("203.0.113.0/24"))),
            verdict: .stop
        )
        let policy = Policy(
            generation: 1,
            mode: .guard,
            scopes: [],
            rules: [stop, hold],
            grants: [],
            paused: .none,
            settings: .standard
        )
        #expect(policy.rulesByPrecedence.map(\.id) == [hold.id, stop.id])
        let flow = Fixture.destination(
            [Fixture.name("code.example", .tlsClientHello)],
            address: Address.v4("203.0.113.7")
        )
        let uses = policy.rulesByPrecedence.map { $0.use(for: flow, expansion: Self.expansion) }
        #expect(uses == [.floor, .decides])
        // The first rule that decides is the Stop rule.
        #expect(policy.rulesByPrecedence.first { $0.use(for: flow, expansion: Self.expansion) == .decides } == stop)
    }

    /// The review's point (c): a Note rule counts as loosening. With Never 203.0.113.0/24 and a Note rule on
    /// code.example, a flow there that names code.example only in TLS gets no Note from the rule.
    @Test func `a Note rule does not match a server name`() {
        let note = Rule(
            id: RuleID(rawValue: Fixture.id(1)),
            subject: .everyone,
            destination: ScopeEntry(.host(Fixture.domain("code.example"))),
            verdict: .note
        )
        let flow = Fixture.destination(
            [Fixture.name("code.example", .tlsClientHello)],
            address: Address.v4("203.0.113.7")
        )
        #expect(note.effect == .loosens)
        #expect(note.use(for: flow, expansion: Self.expansion) == nil)
        #expect(note.use(for: Fixture.named("code.example"), expansion: Self.expansion) == .decides)
    }

    @Test func `every name of a source is kept, up to the cap, and the rest are counted`() {
        // The review's case: two DNS answers, good.example then evil.example, and Never evil.example.
        let never = ScopeEntry(.host(Fixture.domain("evil.example")))
        let two = Fixture.destination([
            Fixture.name("good.example", .dnsAnswer), Fixture.name("evil.example", .dnsAnswer),
        ])
        #expect(two.names.count == 2)
        #expect(never.use(for: two, verdict: .stop, agent: nil, expansion: Self.expansion) == .decides)

        let flood = (0 ..< 20).map { Fixture.name("n\($0).example", .tlsClientHello) }
            + [Fixture.name("named.example", .flow)]
        let capped = Fixture.destination(flood)
        #expect(FlowDestination.namesPerSource == 16)
        #expect(capped.names.count == 17)
        #expect(capped.namesLeftOut == 4)
        // The flow's own name is not crowded out by names from another source.
        let bound = ScopeEntry(.host(Fixture.domain("named.example")))
        #expect(bound.use(for: capped, verdict: .pass, agent: nil, expansion: Self.expansion) == .decides)
    }

    @Test func `a decoded destination keeps its count of names left out`() throws {
        let flood = (0 ..< 18).map { Fixture.name("n\($0).example", .dnsAnswer) }
        let destination = Fixture.destination(flood)
        let decoded = try Coding.throughJSON(destination)
        #expect(decoded == destination)
        #expect(decoded.namesLeftOut == 2)
    }

    @Test func `only a name that can match takes one of the places`() {
        // Sixteen texts that are no name, then a real one, all from TLS: the real one is kept.
        let junk = (0 ..< 16).map { Fixture.name("junk\($0).example:443", .tlsClientHello) }
        let destination = Fixture.destination(junk + [Fixture.name("evil.example", .tlsClientHello)])
        #expect(destination.names == [Fixture.name("evil.example", .tlsClientHello)])
        #expect(destination.namesLeftOut == 16)
        let never = ScopeEntry(.host(Fixture.domain("evil.example")))
        #expect(never.use(for: destination, verdict: .stop, agent: nil, expansion: Self.expansion) == .decides)
        let onlyJunk = Fixture.destination([Fixture.name("203.0.113.7", .flow), Fixture.name("", .dnsAnswer)])
        #expect(onlyJunk.names.isEmpty)
        #expect(onlyJunk.namesLeftOut == 2)
    }
}
