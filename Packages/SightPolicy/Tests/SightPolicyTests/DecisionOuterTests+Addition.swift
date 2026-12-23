// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Which session is named where an agent started itself again and nothing in either one's scope lets the flow through
/// (policy-engine §2). Add to scope puts an entry into the scope for the session's own project, or into a copy made for
/// that project, so it lets the next flow through only where that scope is the outer session's as well.
extension DecisionOuterTests {
    /// Two sessions of one agent, one inside the other, and the scopes the agent has.
    struct Pair {
        static let projects = [nil, Fixture.project, TableFixture.otherProject]

        let agent: AgentKey
        let scopes: [Scope]
        let own: FlowSession
        let outer: FlowSession
        /// Whether the table knows the outer session, and so its project.
        let isOuterKnown: Bool

        /// Every place the two can work in, with every choice of a default scope and one for either project, for an
        /// agent the registry gives a default scope and for one it does not.
        static let all: [Pair] = [Fixture.agent, DecisionCase.unlisted].flatMap { agent in
            (0 ..< 1 << projects.count).flatMap { chosen in
                [OnNew.scored, .hold].flatMap { onNew in
                    let scopes = projects.enumerated().filter { chosen >> $0.offset & 1 == 1 }.map { index, project in
                        DecisionCase.scope(
                            index + 1,
                            owner: try! ActorRef.agent(key: agent),
                            project: project,
                            onNew: onNew
                        )
                    }
                    return pairs(of: agent, scopes)
                }
            }
        }

        private static func pairs(of agent: AgentKey, _ scopes: [Scope]) -> [Pair] {
            let roots = [60, 61].map { TableFixture.root(pid: $0, agent: agent) }
            return projects.flatMap { own in
                (projects.map { ($0, true) } + [(nil, false)]).map { around, isKnown in
                    Pair(
                        agent: agent,
                        scopes: scopes,
                        own: DecisionCase.session(roots[0], inside: [roots[1]], project: own),
                        outer: DecisionCase.session(roots[1], project: around),
                        isOuterKnown: isKnown
                    )
                }
            }
        }

        /// What becomes of a flow to a new site: the inner session's, or the outer one's own.
        func decide(from session: FlowSession? = nil, under policy: Policy, isOwnKnown: Bool = true) -> Decision {
            DecisionCase.decide(
                Fixture.named("new.example"),
                from: .session(session ?? own),
                under: policy,
                sessions: (isOwnKnown ? [own] : []) + (isOuterKnown ? [outer] : [])
            )
        }

        /// The policy after Add to scope for that flow, as the prompt and the review queue make the change.
        func adding(to policy: Policy) throws -> Policy {
            let reach = HoldReach(actor: .session(own), destination: Fixture.named("new.example"), reason: .scored)
            return try policy.applying(.addition(ScopeAddition(
                owner: #require(reach.owner),
                project: reach.project,
                list: .mayReach,
                entry: #require(reach.mayReach),
                newScope: TableFixture.scopeID(9),
                startingFrom: agent == Fixture.agent ? .codingAgent : .custom
            )))
        }

        var said: String {
            let around = isOuterKnown ? "\(outer.project)" : "not in the table"
            let held = scopes.map { $0.project.map { "\($0)" } ?? "default" }
            return "\(agent), \(held), \(own.project) in \(around)"
        }
    }

    @Test(arguments: [Mode.guard, .lockdown])
    func `an outer session of the same agent is named exactly where Add to scope would leave it holding the flow`(
        mode: Mode
    ) throws {
        var named = 0
        for pair in Pair.all {
            let policy = Case.policy(mode, scopes: pair.scopes)
            let decision = pair.decide(under: policy)
            #expect(decision.verdict == (mode == .guard ? .hold : .stop), "\(pair.said)")
            let changed = try pair.adding(to: policy)
            // The outer session's own flow says whether its limits still stand in the way.
            let outers = pair.decide(from: pair.outer, under: changed)
            #expect((decision.outer == nil) == (outers.verdict == .pass), "\(pair.said): \(outers.summary)")
            // Where they do not, the entry is enough for a session whose project is known.
            let after = pair.decide(under: changed)
            let isEnough = decision.outer == nil && pair.own.scopeProject != nil
            #expect(!isEnough || after.verdict == .pass, "\(pair.said): \(after.summary)")
            named += decision.outer == nil ? 0 : 1
        }
        // Both answers come often.
        #expect(named > Pair.all.count / 4 && named < Pair.all.count * 3 / 4, "\(named) of \(Pair.all.count)")
    }

    /// Before the table knows the session it may be under any of the agent's scopes, and the first of them is named for
    /// it. Then an outer session may be named where the entry would have been enough, but never the other way round.
    @Test func `an outer session that would hold on is named for a session the table does not know yet too`() throws {
        for pair in Pair.all {
            let policy = Case.policy(scopes: pair.scopes)
            let decision = pair.decide(under: policy, isOwnKnown: false)
            let outers = try pair.decide(from: pair.outer, under: pair.adding(to: policy))
            #expect(decision.outer != nil || outers.verdict == .pass, "\(pair.said): \(outers.summary)")
        }
    }
}
