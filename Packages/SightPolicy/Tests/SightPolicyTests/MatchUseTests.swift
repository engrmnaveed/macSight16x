// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy
import Testing

/// How a match counts: a confirmed match decides; an unconfirmed one decides only a Stop and is a floor for a Hold or
/// a Note (the lead's rulings 1 and T2), so nothing a program supplies or hides can weaken a verdict.
@Suite("Match use")
struct MatchUseTests {
    static let expansion = StandInExpansion()

    /// Every verdict with every basis: a confirmed match decides; an unconfirmed one decides only a Stop, is a floor
    /// for a Hold or a Note, and counts for nothing when it would pass.
    @Test(arguments: [
        (Verdict.pass, MatchBasis.confirmed, MatchUse?.some(.decides)),
        (.note, .confirmed, .decides),
        (.hold, .confirmed, .decides),
        (.stop, .confirmed, .decides),
        (.pass, .unconfirmed, nil),
        (.note, .unconfirmed, .floor),
        (.hold, .unconfirmed, .floor),
        (.stop, .unconfirmed, .decides),
    ])
    func `a match is used as its basis and its verdict allow`(_ verdict: Verdict, basis: MatchBasis, use: MatchUse?) {
        #expect(MatchUse(verdict: verdict, basis: basis) == use)
    }

    /// Round one's worry: a Note rule on a name only the program supplied must not pre-empt a later Stop. It is only a
    /// floor (the lead's ruling T2), so it cannot: the next test shows the Stop still deciding.
    @Test func `a Note rule on a server name is only a floor`() {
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
        #expect(note.effect == .tightens)
        #expect(note.use(for: flow, expansion: Self.expansion) == .floor)
        #expect(note.use(for: Fixture.named("code.example"), expansion: Self.expansion) == .decides)
    }

    /// Its twin. A Note rule on code.example, then a Stop rule on 203.0.113.0/24: a flow there that names code.example
    /// only in TLS meets the Note as a floor and the Stop decides. With no Stop rule, the floor leaves it at least
    /// Note.
    @Test func `a Note rule on a server name leaves a later Stop to decide, and leaves at least Note`() {
        let note = Rule(
            id: RuleID(rawValue: Fixture.id(1)),
            subject: .everyone,
            destination: ScopeEntry(.host(Fixture.domain("code.example"))),
            verdict: .note
        )
        let stop = Rule(
            id: RuleID(rawValue: Fixture.id(2)),
            subject: .everyone,
            destination: ScopeEntry(.range(Address.range("203.0.113.0/24"))),
            verdict: .stop
        )
        let flow = Fixture.destination(
            [Fixture.name("code.example", .tlsClientHello)],
            address: Address.v4("203.0.113.7")
        )
        let both = Policy(
            generation: 1,
            mode: .guard,
            scopes: [],
            rules: [stop, note],
            grants: [],
            paused: .none,
            settings: .standard
        )
        #expect(both.rulesByPrecedence.map(\.id) == [note.id, stop.id])
        #expect(both.rulesByPrecedence.map { $0.use(for: flow, expansion: Self.expansion) } == [.floor, .decides])
        #expect(both.rulesByPrecedence.first { $0.use(for: flow, expansion: Self.expansion) == .decides } == stop)

        var alone = both
        alone.rules = [note]
        let uses = alone.rulesByPrecedence.map { ($0.verdict, $0.use(for: flow, expansion: Self.expansion)) }
        #expect(uses.count == 1)
        #expect(uses.first?.0 == .note)
        #expect(uses.first?.1 == .floor)
    }

    /// Hiding the address or using the NAT64 form no longer turns a Note into a Pass: a Note rule on a block is a floor
    /// for both.
    @Test func `a Note rule on a block is a floor for an unknown address and for the NAT64 form`() {
        let note = Rule(
            id: RuleID(rawValue: Fixture.id(3)),
            subject: .everyone,
            destination: ScopeEntry(.range(Address.range("203.0.113.0/24"))),
            verdict: .note
        )
        #expect(note.use(for: Fixture.at(Address.v4("203.0.113.7")), expansion: Self.expansion) == .decides)
        #expect(note.use(for: Fixture.destination(address: nil), expansion: Self.expansion) == .floor)
        #expect(note.use(for: Fixture.at(Address.v6("64:ff9b::cb00:7107")), expansion: Self.expansion) == .floor)
        #expect(note.use(for: Fixture.at(Address.v4("198.51.100.7")), expansion: Self.expansion) == nil)
    }
}
