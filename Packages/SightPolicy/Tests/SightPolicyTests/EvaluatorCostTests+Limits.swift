// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What deciding a flow costs at the caps of a policy, of the knowledge base and of the flow itself (`LongestWalk`).
/// They are the longest walks found, each of them under a policy that the app would save.
extension EvaluatorCostTests {
    /// A flow, and all that is read to decide it.
    struct Longest {
        var name: String
        var policy: Policy
        let destination: FlowDestination
        var classes = DestinationClasses.none
        var history = DestinationHistory.none
        var actor = FlowActor.session(LongestWalk.nineAgents.key)
        var records = LongestWalk.nineAgents.records
        var moment = EvaluationMoment(time: DecisionCase.now)

        /// What gives the verdict in Guard, for the flow's own actor or for a session around it. It is the last thing
        /// asked, after every list, rule and grant, or an entry or a rule that is only a floor and is named because
        /// the last thing asked holds the flow too: none of them ended the walk early.
        var reason = ReasonCode.scored

        /// Whether the reason is a floor, which no confirmed match is.
        var isFloor: Bool {
            [.rule, .alwaysAsk].contains(reason)
        }
    }

    /// An address no flow here goes to.
    static func address(_ index: Int) -> ScopeEntry.Target {
        .address(.ipv6(high: 0x2001_0DB8 << 32, low: UInt64(0x10000 + index)))
    }

    /// Everything at once: a flow with all the names it can have, in the policy, in the knowledge base and in every
    /// agent's history, and each agent with all it may have.
    static func everything(
        _ around: LongestWalk.Around = LongestWalk.nineAgents,
        scopes: Int = TableBudget.scopesOfOneAgent,
        on kind: LongestWalk.Kind = .names,
        names: LongestWalk.Names = LongestWalk.longNames
    ) throws -> Longest {
        let actors = try around.agents.map(ActorRef.agent(key:))
        return try Longest(
            name: "\(around.name), \(scopes) scopes each on \(kind), \(names.shape)",
            policy: DecisionCase.policy(
                scopes: LongestWalk.scopes(scopes, around.agents, kind, names) + [LongestWalk.everyLength],
                rules: LongestWalk.rules(actors.map(RuleSubject.actor), kind, names),
                grants: LongestWalk.grants(actors, names)
            ),
            destination: names.destination(),
            classes: LongestWalk.classes(names),
            history: LongestWalk.history(names, of: actors),
            actor: .session(around.key),
            records: around.records,
            // No rule for the flow's own agent is on a whole name, so what it meets first is its Always ask lists.
            reason: kind == .claimed ? .alwaysAsk : .scored
        )
    }

    /// The longest decision found, by the review: everything at once on the names the program only claimed, with the
    /// knowledge base and the grants full of names beside the flow's, and a grant for each session, all of them ended.
    static func besideSiblings() throws -> Longest {
        let (around, names) = (LongestWalk.nineAgents, LongestWalk.longNames)
        var longest = try everything(on: .claimed)
        longest.name = "beside its names' siblings, all sessions ended: " + longest.name
        longest.policy.grants = try LongestWalk.siblingGrants(around, names)
        longest.classes = try LongestWalk.fullClasses(names)
        longest.moment = try LongestWalk.moment(around, names)
        return longest
    }

    /// An app has one scope and no session around it, so its lists may be as long as the policy's shares.
    static func app(_ kind: LongestWalk.Kind, entries: Int) throws -> Longest {
        let names = LongestWalk.longNames
        let app = ActorRef.app(signature: LongestWalk.app)
        return try Longest(
            name: "an app with one list of \(entries) on \(kind)",
            policy: DecisionCase.policy(scopes: [
                CompileCase.scope(1, owner: app, never: (0 ..< entries).map { kind.entry($0, names) }),
            ]),
            destination: names.destination(),
            classes: LongestWalk.classes(names),
            history: LongestWalk.history(names, of: [app]),
            actor: .app(signature: LongestWalk.app)
        )
    }

    /// Nobody knows the address, so any entry on one may be where the flow goes.
    static func withoutAddress(_ subjects: [RuleSubject]) -> Longest {
        let names = LongestWalk.longNames
        return Longest(
            name: "4,096 rules on addresses for \(subjects.count) subjects, address not known",
            policy: DecisionCase.policy(rules: LongestWalk.rules(subjects, .addresses, names)),
            destination: names.destination(nil),
            reason: .rule
        )
    }

    static func longest() throws -> [Longest] {
        let agents = try LongestWalk.agents.map { try RuleSubject.actor(.agent(key: $0)) }
        var all = try [
            besideSiblings(),
            everything(names: LongestWalk.Names(labels: 4, of: "abcdefghijklmnop")),
            everything(names: LongestWalk.Names(labels: 16, of: "a")),
            everything(names: LongestWalk.Names(labels: 127, of: "a")),
            everything(),
            everything(LongestWalk.oneAgent),
            everything(scopes: 3),
            everything(scopes: 1),
        ]
        for kind in LongestWalk.Kind.allCases where kind != .names {
            all += try [everything(on: kind), everything(scopes: 3, on: kind)]
        }
        return try all + [
            withoutAddress([.everyone]),
            withoutAddress(agents),
            app(.names, entries: 120_000),
            app(.ports, entries: 100_000),
        ]
    }

    /// The filter may take 1 ms for a flow (`handleNewFlow`). Only here is a time compared with it, in a run that is
    /// asked for: only a Mac with nothing else to do can hold the evaluator to it. On a busy one the first of these has
    /// gone past it at the 99th percentile (policy-engine §8.6), and the test then fails.
    @Test func `the longest decisions within the caps`() throws {
        for item in try Self.longest() {
            _ = try AdmittedPolicy(item.policy)
            let compiler = PolicyCompiler(
                registry: LongestWalk.registry,
                classes: item.classes,
                suffixes: TableFixture.suffixes
            )
            let table = try compiler.compile(item.policy, sessions: item.records, history: item.history)
            let flow = SignalCase.flow(item.destination, from: item.actor)
            let asked = Array(repeating: Asked(flow: flow, facts: SignalCase.quiet), count: 200)
            for mode in [Mode.guard, .watch] {
                let evaluator = PolicyEvaluator(table.with(header: table.header.with(mode: mode)))
                if mode == .guard {
                    let decision = evaluator.evaluate(flow, facts: SignalCase.quiet, at: item.moment).decision
                    #expect((decision.outer?.reason ?? decision.reason) == item.reason, "\(item.name)")
                    #expect(decision.isConfirmed != item.isFloor, "\(item.name)")
                }
                let times = Self.times(evaluator, asked, item.moment)
                Self.report("\(item.name), \(mode)", times)
                let slow = times.processor[times.processor.count * 99 / 100]
                #expect(slow < 1000, "\(item.name), \(mode): \(slow) us at the 99th percentile")
            }
        }
    }
}
