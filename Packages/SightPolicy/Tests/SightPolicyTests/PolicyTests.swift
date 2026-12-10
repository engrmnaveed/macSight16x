// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightPolicy
import Testing

/// A whole policy codes and decodes as itself, and every value in it is checked again on the way in.
@Suite("Policies")
struct PolicyTests {
    static let sample: Policy = {
        let agent = ActorRef.agent(key: Fixture.agent)
        var scope = Preset.codingAgent.scope(
            id: ScopeID(rawValue: Fixture.id(1)),
            owner: agent,
            project: Fixture.project
        )
        scope.never = [ScopeEntry(.domain(Fixture.domain("paste.example")))]
        scope.alwaysAsk = [ScopeEntry(.range(Address.range("2001:db8::/32")), ports: PortRange(22))]
        let rules = [
            Rule(
                id: RuleID(rawValue: Fixture.id(2)),
                subject: .agentInProject(agent: Fixture.agent, project: Fixture.project),
                destination: ScopeEntry(.service(try! ServiceKey("example-service"))),
                verdict: .pass
            ),
            Rule(
                id: RuleID(rawValue: Fixture.id(3)),
                subject: .everyone,
                destination: ScopeEntry(.anywhere, ports: try! PortRange(6000, 6999), direction: .inbound),
                verdict: .stop
            ),
            Rule(
                id: RuleID(rawValue: Fixture.id(4)),
                subject: .session(root: Fixture.root),
                destination: ScopeEntry(.address(Address.v6("2001:db8::7"))),
                verdict: .hold
            ),
        ]
        let grant = try! Grant.forSession(
            id: GrantID(rawValue: Fixture.id(5)),
            root: Fixture.root,
            destination: .host(Fixture.domain("api.code.example")),
            issued: PolicyTime(microseconds: 1_796_000_000_000_000)
        )
        return Policy(
            generation: 42,
            mode: .guard,
            scopes: [scope, Preset.trusted.scope(id: ScopeID(rawValue: Fixture.id(6)), owner: .system, project: nil)],
            rules: rules,
            grants: [grant],
            paused: Policy.Paused(actors: [.agent(key: Fixture.otherAgent)], allAgents: true),
            settings: .standard
        )
    }()

    @Test func `a policy codes and decodes as itself`() throws {
        #expect(try Coding.throughJSON(Self.sample) == Self.sample)
        #expect(try Coding.throughPropertyList(Self.sample) == Self.sample)
    }

    @Test func `the standard settings are the documented starting values`() {
        let settings = PolicySettings.standard
        #expect(settings.noteFrom == 3)
        #expect(settings.holdFrom == 6)
        #expect(settings.holdTimeoutSeconds == 30)
        #expect(settings.holdCapSeconds == 60)
        #expect(settings.agentTimeout == .stop)
        #expect(settings.appTimeout == .pass)
    }

    /// The sample policy's JSON with one value changed, which decoding must refuse.
    @Test(arguments: [
        ("a domain that is not canonical", "paste.example", "Paste.example"),
        ("a category that is not a key", "code-hosting", "Code Hosting"),
        ("a block with host bits", "[32,1,13,184,0,0,0,0,0,0,0,0,0,0,0,0]", "[32,1,13,184,0,0,0,0,0,0,0,0,0,0,0,1]"),
        ("ports out of order", #""lowest":6000"#, #""lowest":7000"#),
    ])
    func `a policy with a value that breaks its rules is refused whole`(
        _ what: String,
        original: String,
        replacement: String
    ) throws {
        let json = try #require(String(data: JSONEncoder().encode(Self.sample), encoding: .utf8))
        #expect(json.contains(original), "\(what): the sample holds the value")
        let broken = json.replacingOccurrences(of: original, with: replacement)
        #expect(throws: (any Error).self, "\(what)") { try Coding.decode(Policy.self, json: broken) }
    }
}
