// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
import SightPolicy
import Testing

/// A name the program supplies can make a verdict stricter, never looser (ruling L1). The binding table of plan §11.
@Suite("Bound and claimed names")
struct NameBindingTests {
    static let expansion = StandInExpansion()
    static let codeDomain = ScopeEntry(.domain(Fixture.domain("code.example")))

    @Test func `only the flow's own name is bound until its sources say more`() {
        #expect(NameBinding(.flow) == .bound)
        #expect(NameBinding(.dnsAnswer) == .claimed)
        #expect(NameBinding(.tlsClientHello) == .claimed)
    }

    @Test func `an entry that loosens accepts only a bound name or the address`() {
        #expect(EntryEffect.loosens.accepts(.boundNameOrAddress))
        #expect(!EntryEffect.loosens.accepts(.claimedName))
        #expect(EntryEffect.tightens.accepts(.boundNameOrAddress))
        #expect(EntryEffect.tightens.accepts(.claimedName))
    }

    /// The names a flow carries, an entry, and whether it matches for an entry that loosens and one that tightens.
    struct Case {
        let what: String
        let names: [ObservedHostName]
        let entry: ScopeEntry
        let loosens: Bool
        let tightens: Bool

        init(_ what: String, _ names: [ObservedHostName], _ entry: ScopeEntry, _ loosens: Bool, _ tightens: Bool) {
            self.what = what
            self.names = names
            self.entry = entry
            self.loosens = loosens
            self.tightens = tightens
        }
    }

    static let cases: [Case] = [
        Case("the flow's own name", [Fixture.name("api.code.example", .flow)], codeDomain, true, true),
        Case("a DNS answer", [Fixture.name("api.code.example", .dnsAnswer)], codeDomain, false, true),
        Case("a TLS server name", [Fixture.name("api.code.example", .tlsClientHello)], codeDomain, false, true),
        Case(
            "a bound name elsewhere and a claimed name in the entry",
            [Fixture.name("docs.example", .flow), Fixture.name("api.code.example", .tlsClientHello)],
            codeDomain, false, true
        ),
        Case(
            "a bound name in the entry and a claimed name elsewhere",
            [Fixture.name("api.code.example", .flow), Fixture.name("docs.example", .tlsClientHello)],
            codeDomain, true, true
        ),
        Case(
            "a claimed name that is no name",
            [Fixture.name("api.code.example:443", .tlsClientHello)],
            codeDomain, false, false
        ),
        Case(
            "a claimed name, matched by the address instead",
            [Fixture.name("api.code.example", .tlsClientHello)],
            ScopeEntry(.range(Address.range("192.0.2.0/24"))), true, true
        ),
        Case(
            "a claimed name, with a host entry",
            [Fixture.name("api.code.example", .tlsClientHello)],
            ScopeEntry(.host(Fixture.domain("api.code.example"))), false, true
        ),
        Case(
            "a claimed name, with a category entry",
            [Fixture.name("api.code.example", .tlsClientHello)],
            ScopeEntry(.category(.codeHosting)), false, true
        ),
        Case(
            "a claimed name, with the agent's model provider",
            [Fixture.name("api.model.example", .tlsClientHello)],
            ScopeEntry(.ownModelProvider), false, true
        ),
    ]

    @Test(arguments: 0 ..< cases.count)
    func `a claimed name matches only entries that tighten`(_ index: Int) {
        let item = Self.cases[index]
        let destination = Fixture.destination(item.names)
        let loosening = item.entry.matches(
            destination,
            effect: .loosens,
            agent: Fixture.agent,
            expansion: Self.expansion
        )
        let tightening = item.entry.matches(
            destination,
            effect: .tightens,
            agent: Fixture.agent,
            expansion: Self.expansion
        )
        #expect(loosening == item.loosens, "loosens: \(item.what)")
        #expect(tightening == item.tightens, "tightens: \(item.what)")
    }

    @Test func `a server name cannot carry a flow to another address into a scope`() {
        // An agent opens 203.0.113.7 and names a code host in its TLS handshake.
        let destination = Fixture.destination(
            [Fixture.name("api.code.example", .tlsClientHello)],
            address: Address.v4("203.0.113.7")
        )
        for list in ScopeList.allCases {
            let hit = Self.codeDomain.matches(
                destination,
                effect: list.effect,
                agent: Fixture.agent,
                expansion: Self.expansion
            )
            #expect(hit == (list != .mayReach), "\(list)")
        }
    }

    @Test func `a match on a claimed name is reported as one`() {
        let claimed = Fixture.destination([Fixture.name("api.code.example", .tlsClientHello)])
        let both = Fixture.destination([
            Fixture.name("api.code.example", .tlsClientHello), Fixture.name("api.code.example", .flow),
        ])
        #expect(Self.codeDomain.match(claimed, agent: nil, expansion: Self.expansion) == .claimedName)
        #expect(Self.codeDomain.match(both, agent: nil, expansion: Self.expansion) == .boundNameOrAddress)
    }

    @Test func `only the first name from each source is kept`() {
        let destination = Fixture.destination([
            Fixture.name("docs.example", .flow), Fixture.name("api.code.example", .flow),
        ])
        #expect(destination.names == [Fixture.name("docs.example", .flow)])
        #expect(Self.codeDomain.match(destination, agent: nil, expansion: Self.expansion) == nil)
    }

    @Test func `each list's entries loosen or tighten as their verdict does`() {
        #expect(ScopeList.allCases == [.never, .alwaysAsk, .mayReach])
        #expect(ScopeList.allCases.map(\.verdict) == [.stop, .hold, .pass])
        #expect(ScopeList.allCases.map(\.effect) == [.tightens, .tightens, .loosens])
    }
}
