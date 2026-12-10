// SPDX-License-Identifier: Apache-2.0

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
            .session(root: Fixture.root),
            .agentInProject(agent: Fixture.agent, project: Fixture.project),
            .actor(Self.agent),
            .everyone,
        ]
        #expect(subjects.map(\.specificity) == [0, 1, 2, 3])
        #expect(subjects.map(\.agent) == [Fixture.agent, Fixture.agent, Fixture.agent, nil])
    }

    @Test func `a narrower subject comes first, whatever its destination or verdict`() {
        let session = Self.rule(9, .session(root: Fixture.root), .anywhere, .pass)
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
            Self.rule(4, .session(root: Fixture.root), .category(.codeHosting), .hold),
            Self.rule(5, .agentInProject(agent: Fixture.agent, project: Fixture.project), Self.host, .pass),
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

    @Test func `subjects compare agent keys byte for byte`() {
        let plain = RuleSubject.agentInProject(agent: AgentKey(rawValue: "agent-K"), project: Fixture.project)
        let lookAlike = RuleSubject.agentInProject(
            agent: AgentKey(rawValue: "agent-\u{212A}"),
            project: Fixture.project
        )
        #expect("agent-K" == "agent-\u{212A}")
        #expect(plain != lookAlike)
        #expect(Set([plain, lookAlike]).count == 2)
    }

    @Test func `sessions are told apart by the kind of rule that recognized them, and hash as they compare`() {
        var byPath = Fixture.root
        byPath.rule = .executablePath
        let bySignature = RuleSubject.session(root: Fixture.root)
        let other = RuleSubject.session(root: byPath)
        #expect(bySignature != other)
        #expect(Set([bySignature, other]).count == 2)
        #expect(Set([bySignature, RuleSubject.session(root: Fixture.root)]).count == 1)
        let subjects: [RuleSubject] = [
            bySignature, other, .agentInProject(agent: Fixture.agent, project: Fixture.project),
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
