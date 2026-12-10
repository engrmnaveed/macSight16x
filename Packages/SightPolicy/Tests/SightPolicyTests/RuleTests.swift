// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightPolicy
import Testing

/// Rules are applied by subject, then destination, then the stricter verdict, never in the person's order (L2).
@Suite("Rules")
struct RuleTests {
    static func rule(
        _ last: Int,
        _ subject: RuleSubject,
        _ target: ScopeEntry.Target,
        _ verdict: Verdict
    ) -> Rule {
        Rule(
            id: RuleID(rawValue: Fixture.id(last)),
            subject: subject,
            destination: ScopeEntry(target),
            verdict: verdict
        )
    }

    static let host = ScopeEntry.Target.host(Fixture.domain("api.code.example"))
    static let domain = ScopeEntry.Target.domain(Fixture.domain("code.example"))
    static let agent = Fixture.agentActor

    @Test func `subjects run from a session to everyone`() {
        let subjects: [RuleSubject] = [
            Fixture.sessionSubject,
            Fixture.projectSubject,
            .actor(Self.agent),
            .everyone,
        ]
        #expect(subjects.map(\.specificity) == [0, 1, 2, 3])
        #expect(subjects.map(\.agent) == [Fixture.agent, Fixture.agent, Fixture.agent, nil])
    }

    @Test func `a narrower subject comes first, whatever its destination or verdict`() {
        let session = Self.rule(9, Fixture.sessionSubject, .anywhere, .pass)
        let actor = Self.rule(1, .actor(Self.agent), Self.host, .stop)
        #expect(session.precedence < actor.precedence)
    }

    @Test func `with equal subjects, a narrower destination comes first, whatever its verdict`() {
        let host = Self.rule(9, .actor(Self.agent), Self.host, .pass)
        let domain = Self.rule(1, .actor(Self.agent), Self.domain, .stop)
        #expect(host.precedence < domain.precedence)
    }

    @Test func `with equal subjects and destinations, the stricter verdict comes first`() {
        let verdicts: [Verdict] = [.pass, .note, .hold, .stop]
        let rules = verdicts.enumerated().map { Self.rule(9 - $0.offset, .everyone, Self.domain, $0.element) }
        #expect(rules.sorted { $0.precedence < $1.precedence }.map(\.verdict) == [.stop, .hold, .note, .pass])
    }

    @Test func `rules that tie in everything else are ordered by their identifier's bytes`() {
        let first = Self.rule(1, .everyone, Self.domain, .stop)
        let second = Self.rule(2, .everyone, Self.domain, .stop)
        #expect(first.precedence < second.precedence)
        #expect(!(second.precedence < first.precedence))
        #expect(!(first.precedence < first.precedence))
    }

    @Test func `the person's order never changes the order rules are applied in`() {
        let rules = [
            Self.rule(1, .everyone, .anywhere, .note),
            Self.rule(2, .actor(Self.agent), Self.domain, .pass),
            Self.rule(3, .actor(Self.agent), Self.domain, .stop),
            Self.rule(4, Fixture.sessionSubject, .category(.codeHosting), .hold),
            Self.rule(5, Fixture.projectSubject, Self.host, .pass),
            Self.rule(6, .actor(.system), .address(Fixture.documentationAddress), .stop),
        ]
        let expected = [4, 5, 6, 3, 2, 1].map { RuleID(rawValue: Fixture.id($0)) }
        // Every one of the 720 orders the person could list them in.
        for order in Self.permutations(of: rules) {
            let policy = Policy(
                generation: 1,
                mode: .guard,
                scopes: [],
                rules: order,
                grants: [],
                paused: .none,
                settings: .standard
            )
            #expect(policy.rulesByPrecedence.map(\.id) == expected)
        }
    }

    static func permutations<Element>(of items: [Element]) -> [[Element]] {
        guard let first = items.first else { return [[]] }
        return permutations(of: Array(items.dropFirst())).flatMap { rest in
            (0 ... rest.count).map { index in
                var order = rest
                order.insert(first, at: index)
                return order
            }
        }
    }

    @Test(arguments: [
        (Verdict.pass, EntryEffect.loosens),
        (.note, .loosens),
        (.hold, .tightens),
        (.stop, .tightens),
    ])
    func `a rule that passes or notes loosens, and one that holds or stops tightens`(
        _ verdict: Verdict,
        effect: EntryEffect
    ) {
        #expect(Self.rule(1, .everyone, Self.domain, verdict).effect == effect)
    }

    /// The review's case: a Stop rule for the key "" was accepted and never applied, so it failed open.
    @Test(arguments: ["", "agent-K", "agent-\u{212A}", "Example", String(repeating: "a", count: 65)])
    func `a subject never holds an agent key the registry would refuse`(_ key: String) throws {
        var root = Fixture.root
        root.agent = AgentKey(rawValue: key)
        #expect(throws: ModelRefusal.keyNotAllowed) {
            try RuleSubject.agentInProject(agent: AgentKey(rawValue: key), project: Fixture.project)
        }
        #expect(throws: ModelRefusal.keyNotAllowed) { try RuleSubject.session(root: root) }
        let json = try #require(String(data: JSONEncoder().encode(Fixture.projectSubject), encoding: .utf8))
        let bad = json.replacingOccurrences(of: "example-agent", with: key)
        #expect(throws: (any Error).self) { try Coding.decode(RuleSubject.self, json: bad) }
        let rule = try #require(String(data: JSONEncoder().encode(Rule(
            id: RuleID(rawValue: Fixture.id(1)),
            subject: Fixture.sessionSubject,
            destination: ScopeEntry(.anywhere),
            verdict: .stop
        )), encoding: .utf8))
        #expect(rule.contains("example-agent"))
        let badRule = rule.replacingOccurrences(of: "example-agent", with: key)
        #expect(throws: (any Error).self) { try Coding.decode(Rule.self, json: badRule) }
    }

    @Test func `subjects code and decode`() throws {
        let subjects: [RuleSubject] = [
            Fixture.sessionSubject, Fixture.projectSubject, .actor(Fixture.agentActor), .actor(.system), .everyone,
        ]
        #expect(try Coding.throughJSON(subjects) == subjects)
        #expect(try Coding.throughPropertyList(subjects) == subjects)
        for json in [#"{}"#, #"{"everyone":false}"#, #"{"everyone":true,"actor":{"system":true}}"#] {
            #expect(throws: (any Error).self, "\(json)") { try Coding.decode(RuleSubject.self, json: json) }
        }
    }

    @Test func `sessions are told apart by the kind of rule that recognized them, and hash as they compare`() throws {
        var byPath = Fixture.root
        byPath.rule = .executablePath
        let bySignature = Fixture.sessionSubject
        let other = try RuleSubject.session(root: byPath)
        #expect(bySignature != other)
        #expect(Set([bySignature, other]).count == 2)
        #expect(Set([bySignature, Fixture.sessionSubject]).count == 1)
        let subjects: [RuleSubject] = [
            bySignature, other, Fixture.projectSubject,
            .actor(Fixture.agentActor), .actor(.system), .everyone,
        ]
        for first in subjects {
            for second in subjects where first == second {
                #expect(first.hashValue == second.hashValue)
            }
        }
        #expect(Set(subjects).count == subjects.count)
    }
}
