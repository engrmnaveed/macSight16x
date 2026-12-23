// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What deciding a flow costs near the caps of the table and of the flow itself. They are the longest walks found so
/// far; nothing shows that there is none longer. They have no bound to pass.
extension EvaluatorCostTests {
    /// A policy near the caps, and where the flow goes that it takes longest over.
    struct NearCap {
        let name: String
        let policy: (Mode) -> Policy
        var destination = hidden
    }

    /// Nobody knows its address, so any entry on one may be where it goes.
    static let hidden = Fixture.destination([Fixture.name("a.b.c.never-seen.example")], address: nil)
    static let elsewhere = Fixture.destination(
        [Fixture.name("a.b.c.never-seen.example")],
        address: SignalCase.elsewhere,
        port: 65000
    )

    /// Known by as many names as a flow can have, on a port that none of the entries on them is for.
    static let wellKnown = Fixture.destination(
        [NameSource.flow, .dnsAnswer, .tlsClientHello].enumerated().flatMap { place, source in
            (0 ..< FlowDestination.namesPerSource).map {
                Fixture.name("n\(place * FlowDestination.namesPerSource + $0).example", source)
            }
        },
        address: SignalCase.elsewhere,
        port: 65000
    )

    /// A session the table does not know, so that its bounds are not fully known.
    static let alone = DecisionCase.session(TableFixture.root(pid: 900), project: nil)

    /// One with four others around it in the flow's key and four more in the table's record, all the same agent's: the
    /// most a flow can have.
    static let nested = (
        key: DecisionCase.session(TableFixture.root(pid: 700), inside: roots(710), project: nil),
        record: DecisionCase.session(
            TableFixture.root(pid: 700),
            inside: roots(720),
            project: nil,
            isComplete: false
        )
    )

    static func roots(_ first: Int32) -> [SessionRoot] {
        (first ..< first + 4).map { TableFixture.root(pid: $0) }
    }

    /// An address no flow here goes to.
    static func address(_ index: Int) -> ScopeEntry.Target {
        .address(.ipv6(high: 0x2001_0DB8 << 32, low: UInt64(0x10000 + index)))
    }

    static func rules(_ count: Int, for subject: RuleSubject) -> [Rule] {
        (0 ..< count).map { index in
            Rule(
                id: RuleID(rawValue: Fixture.id(0x200000 + index)),
                subject: subject,
                destination: ScopeEntry(address(index)),
                verdict: .hold
            )
        }
    }

    /// Scopes of one agent, each for a project of its own, with an entry of another kind on each list.
    static func scopes(_ count: Int) -> [Scope] {
        (0 ..< count).map { index in
            Scope(
                id: ScopeID(rawValue: Fixture.id(0x300000 + index)),
                owner: Fixture.agentActor,
                project: ProjectID(rawValue: Fixture.id(0x400000 + index)),
                mayReach: [ScopeEntry(address(index))],
                alwaysAsk: [ScopeEntry(.anywhere, ports: PortRange(22))],
                never: [ScopeEntry(DecisionCase.host("x\(index).example"))],
                onNew: .scored,
                preset: .custom
            )
        }
    }

    /// Grants of one agent, none of which covers the flow.
    static func grants(_ count: Int) -> [Grant] {
        (0 ..< count).map { index in
            try! Grant(
                id: GrantID(rawValue: Fixture.id(0x500000 + index)),
                subject: .actor(Fixture.agentActor),
                destination: .address(.ipv6(high: 0x2001_0DB8 << 32, low: UInt64(0x10000 + index))),
                kind: .untilTime,
                issued: TableFixture.issued,
                expires: TableFixture.issued.adding(microseconds: 3600 * PolicyTime.microsecondsPerSecond)
            )
        }
    }

    /// A scope that reaches anywhere on many ranges of ports, and on none that the flow goes to.
    static func ports(_ count: Int) -> Scope {
        let ranges = (1 ... 512).flatMap { low in
            (512 ..< 768).map { high in try! PortRange(UInt16(low), UInt16(high)) }
        }
        return Scope(
            id: TableFixture.scopeID(1),
            owner: Fixture.agentActor,
            project: nil,
            mayReach: ranges.prefix(count).map { ScopeEntry(.anywhere, ports: $0) },
            alwaysAsk: [],
            never: [],
            onNew: .note,
            preset: .custom
        )
    }

    /// `rules`, `scopes` and `grants` are the most of each that admission takes in one policy (`TableShares`).
    static func nearCaps(rules most: Int, scopes: Int, grants: Int) -> [NearCap] {
        let agents = RuleSubject.actor(Fixture.agentActor)
        return [
            NearCap(name: "\(most) Hold rules for everyone") {
                DecisionCase.policy($0, rules: Self.rules(most, for: .everyone))
            },
            NearCap(name: "\(most) Hold rules for one agent") {
                DecisionCase.policy($0, rules: Self.rules(most, for: agents))
            },
            NearCap(name: "\(scopes) scopes of one agent") {
                DecisionCase.policy($0, scopes: Self.scopes(scopes))
            },
            NearCap(name: "\(scopes) scopes of one agent on 33 names each, 48 names", policy: { mode in
                DecisionCase.policy(mode, scopes: Self.scopes(scopes).map { scope in
                    var scope = scope
                    scope.never = (0 ..< 33).map {
                        ScopeEntry(DecisionCase.host("n\($0).example"), ports: PortRange(22))
                    }
                    return scope
                })
            }, destination: Self.wellKnown),
            NearCap(name: "\(grants) grants of one agent") {
                DecisionCase.policy($0, grants: Self.grants(grants))
            },
            NearCap(name: "100,000 ranges of ports of anywhere", policy: {
                DecisionCase.policy($0, scopes: [Self.ports(100_000)])
            }, destination: Self.elsewhere),
            NearCap(name: "the rules for one agent, its scopes and its grants together") {
                DecisionCase.policy(
                    $0,
                    scopes: Self.scopes(scopes),
                    rules: Self.rules(most, for: agents),
                    grants: Self.grants(grants)
                )
            },
        ]
    }

    @Test func `deciding a flow under policies near the caps`() throws {
        for item in Self.nearCaps(rules: 4096, scopes: 3840, grants: 4096) {
            for mode in [Mode.guard, .watch] {
                let policy = item.policy(mode)
                // The app would take each of them.
                _ = try AdmittedPolicy(policy)
                let evaluator = try PolicyEvaluator(TableFixture.compiler.compile(
                    policy,
                    sessions: [Self.nested.record]
                ))
                for (place, session) in [("one session", Self.alone), ("in eight others", Self.nested.key)] {
                    let flow = SignalCase.flow(item.destination, from: .session(session))
                    let asked = Array(repeating: Asked(flow: flow, facts: SignalCase.quiet), count: 40)
                    Self.report(
                        "\(item.name), \(mode), \(place)",
                        Self.times(evaluator, asked, DecisionCase.now)
                    )
                }
            }
        }
    }

    /// The flow's own caps: 16 names of each source, each as long and with as many parts as a name can have.
    @Test func `deciding a flow with as many names as one can have`() throws {
        let evaluator = try Self.large()
        let sources: [NameSource] = [.flow, .dnsAnswer, .tlsClientHello]
        let last = "abcdefghijklmnop".map(String.init)
        for parts in [4, 127] {
            let first = String(repeating: "a.", count: parts - 1)
            let names = sources.flatMap { source in
                last.map { Fixture.name(first + $0, source) }
            }
            let destination = Fixture.destination(names, address: SignalCase.elsewhere)
            #expect(destination.names.count == 48)
            for (place, session) in [("one session", Self.alone), ("in eight others", Self.nested.key)] {
                let flow = SignalCase.flow(destination, from: .session(session))
                let asked = Array(repeating: Asked(flow: flow, facts: SignalCase.quiet), count: 200)
                Self.report("48 names of \(parts) parts, \(place)", Self.times(evaluator, asked, DecisionCase.now))
            }
        }
    }
}
