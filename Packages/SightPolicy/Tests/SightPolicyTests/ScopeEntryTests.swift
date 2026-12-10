// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
import SightPolicy
import Testing

/// One entry against one destination: every kind of target, ports, direction, and which names an entry may use.
@Suite("Scope entries")
struct ScopeEntryTests {
    static let expansion = StandInExpansion()

    /// The entry's match, for an entry that loosens unless stated.
    static func match(
        _ entry: ScopeEntry,
        _ destination: FlowDestination,
        effect: EntryEffect = .loosens,
        agent: AgentKey? = Fixture.agent
    ) -> MatchBasis? {
        entry.match(destination, effect: effect, agent: agent, expansion: expansion)
    }

    /// A target, a destination it covers and one it does not.
    struct Kind {
        let what: String
        let target: ScopeEntry.Target
        let covered: FlowDestination
        let missed: FlowDestination

        init(_ what: String, _ target: ScopeEntry.Target, _ covered: FlowDestination, _ missed: FlowDestination) {
            self.what = what
            self.target = target
            self.covered = covered
            self.missed = missed
        }
    }

    static let kinds: [Kind] = [
        Kind(
            "a category, by a domain in it",
            .category(.codeHosting),
            Fixture.named("api.code.example"),
            Fixture.named("api.other.example")
        ),
        Kind(
            "a category, by a block in it",
            .category(.codeHosting),
            Fixture.at(Address.v4("198.51.100.20")),
            Fixture.at(Address.v4("203.0.113.20"))
        ),
        Kind(
            "a service",
            .service(try! ServiceKey("example-service")),
            Fixture.named("api.service.example"),
            Fixture.named("www.service.example")
        ),
        Kind(
            "a domain",
            .domain(Fixture.domain("code.example")),
            Fixture.named("api.code.example"),
            Fixture.named("evilcode.example")
        ),
        Kind(
            "a host",
            .host(Fixture.domain("api.code.example")),
            Fixture.named("api.code.example"),
            Fixture.named("eu.api.code.example")
        ),
        Kind(
            "an address",
            .address(Address.v4("203.0.113.7")),
            Fixture.at(Address.v4("203.0.113.7")),
            Fixture.at(Address.v4("203.0.113.8"))
        ),
        Kind(
            "an address, reached as IPv4-mapped",
            .address(Address.v4("203.0.113.7")),
            Fixture.at(Address.v6("::ffff:203.0.113.7")),
            Fixture.at(Address.v6("64:ff9b::cb00:7107"))
        ),
        Kind(
            "a block",
            .range(Address.range("2001:db8::/32")),
            Fixture.at(Address.v6("2001:db8::1")),
            Fixture.at(Address.v6("2001:db9::1"))
        ),
        Kind(
            "anywhere",
            .anywhere,
            Fixture.named("anything.example"),
            Fixture.destination(direction: .known(.inbound))
        ),
        Kind(
            "the agent's own model provider",
            .ownModelProvider,
            Fixture.named("api.model.example"),
            Fixture.named("eu.api.model.example")
        ),
    ]

    @Test(arguments: 0 ..< kinds.count)
    func `every kind of entry matches what it names and nothing else`(_ index: Int) {
        let kind = Self.kinds[index]
        let entry = ScopeEntry(kind.target)
        #expect(Self.match(entry, kind.covered) == .confirmed, "\(kind.what): covered")
        #expect(Self.match(entry, kind.missed) == nil, "\(kind.what): missed")
    }

    @Test func `connected services match nothing until something says which they are`() {
        let entry = ScopeEntry(.connectedServices)
        #expect(Self.match(entry, Fixture.named("api.service.example")) == nil)
        #expect(Self.match(entry, Fixture.at(Fixture.documentationAddress)) == nil)
    }

    @Test func `the agent's own model provider matches nothing without an agent, or for another agent`() {
        let entry = ScopeEntry(.ownModelProvider)
        #expect(Self.match(entry, Fixture.named("api.model.example"), agent: nil) == nil)
        #expect(Self.match(entry, Fixture.named("api.model.example"), agent: Fixture.otherAgent) == nil)
    }

    @Test func `a category or service the knowledge base does not know matches nothing`() throws {
        let category = try ScopeEntry(.category(CategoryKey("messaging")))
        let service = try ScopeEntry(.service(ServiceKey("unknown-service")))
        #expect(Self.match(category, Fixture.named("api.code.example")) == nil)
        #expect(Self.match(service, Fixture.named("api.service.example")) == nil)
    }

    /// An entry's ports (none for any port), the flow's remote port, and whether they match.
    @Test(arguments: [
        ([], 443, true),
        ([], 8443, true),
        ([443, 443], 443, true),
        ([443, 443], 444, false),
        ([443, 443], 442, false),
        ([8000, 8080], 7999, false),
        ([8000, 8080], 8000, true),
        ([8000, 8080], 8080, true),
        ([8000, 8080], 8081, false),
    ])
    func `an entry with a port range covers only ports inside it`(_ bounds: [UInt16], port: UInt16, hit: Bool) throws {
        let ports = try bounds.isEmpty ? nil : PortRange(bounds[0], bounds[1])
        let entry = ScopeEntry(.domain(Fixture.domain("code.example")), ports: ports)
        let destination = Fixture.destination([Fixture.name("api.code.example")], port: port)
        #expect((Self.match(entry, destination) != nil) == hit, "\(bounds) at \(port)")
    }

    @Test func `an unknown port is no port for an entry that loosens, and unconfirmed for one that tightens`() {
        // The review's case: a Never entry on code.example port 22, and a flow whose remote end is not known.
        let destination = Fixture.destination([Fixture.name("api.code.example")], address: nil)
        let withPorts = ScopeEntry(.domain(Fixture.domain("code.example")), ports: PortRange(22))
        let withoutPorts = ScopeEntry(.domain(Fixture.domain("code.example")))
        #expect(Self.match(withPorts, destination, effect: .loosens) == nil)
        #expect(Self.match(withPorts, destination, effect: .tightens) == .unconfirmed)
        #expect(Self.match(withoutPorts, destination, effect: .loosens) == .confirmed)
        #expect(Self.match(withoutPorts, destination, effect: .tightens) == .confirmed)
        #expect(withPorts.use(for: destination, verdict: .stop, agent: nil, expansion: Self.expansion) == .decides)
        #expect(withPorts.use(for: destination, verdict: .hold, agent: nil, expansion: Self.expansion) == .floor)
        #expect(withPorts.use(for: destination, verdict: .pass, agent: nil, expansion: Self.expansion) == nil)
    }

    /// The entry's direction, the flow's, and the match for an entry that loosens and one that tightens.
    @Test(arguments: [
        (
            Direction.outbound,
            Observed<Direction>.known(.outbound),
            MatchBasis?.some(.confirmed),
            MatchBasis?.some(.confirmed)
        ),
        (.outbound, .known(.inbound), nil, nil),
        (.outbound, .unknown(.notReported), nil, .unconfirmed),
        (.outbound, .unknown(.notCovered), nil, .unconfirmed),
        (.inbound, .known(.inbound), .confirmed, .confirmed),
        (.inbound, .known(.outbound), nil, nil),
        (.inbound, .unknown(.notReported), nil, .unconfirmed),
    ])
    func `an entry covers only flows of its own direction, and an unknown direction only unconfirmed`(
        _ entryDirection: Direction,
        flowDirection: Observed<Direction>,
        loosening: MatchBasis?,
        tightening: MatchBasis?
    ) {
        // The review's case: a Never entry for anywhere and a flow whose direction is not known.
        for target in [ScopeEntry.Target.anywhere, .range(Address.range("192.0.2.0/24"))] {
            let entry = ScopeEntry(target, direction: entryDirection)
            let destination = Fixture.destination(direction: flowDirection)
            #expect(Self.match(entry, destination, effect: .loosens) == loosening, "\(target)")
            #expect(Self.match(entry, destination, effect: .tightens) == tightening, "\(target)")
        }
    }

    @Test func `the strongest basis among an entry's patterns counts`() {
        // Code hosting stands for code.example and 198.51.100.0/24. A server name in the first and an address in the
        // second: the address confirms the match, whichever pattern comes first.
        let destination = Fixture.destination(
            [Fixture.name("api.code.example", .tlsClientHello)],
            address: Address.v4("198.51.100.20")
        )
        let entry = ScopeEntry(.category(.codeHosting))
        #expect(Self.match(entry, destination, effect: .loosens) == .confirmed)
        #expect(Self.match(entry, destination, effect: .tightens) == .confirmed)
    }

    @Test func `an entry is outbound unless stated`() {
        #expect(ScopeEntry(.anywhere).direction == .outbound)
    }

    @Test func `the narrowest kinds of target come first`() throws {
        let order: [ScopeEntry.Target] = try [
            .host(Fixture.domain("api.code.example")), .address(Fixture.documentationAddress),
            .domain(Fixture.domain("code.example")), .range(Address.range("192.0.2.0/24")),
            .category(.codeHosting), .service(ServiceKey("example-service")), .ownModelProvider,
            .connectedServices, .anywhere,
        ]
        #expect(order.map(\.specificity) == [0, 0, 1, 1, 2, 2, 2, 2, 3])
    }

    @Test func `entries code and decode`() throws {
        let entries = Self.kinds.map { ScopeEntry($0.target, ports: try! PortRange(80, 443)) }
            + [ScopeEntry(.connectedServices, direction: .inbound)]
        #expect(try Coding.throughJSON(entries) == entries)
        #expect(try Coding.throughPropertyList(entries) == entries)
    }
}
