// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Nothing a program says of itself gets it past what the person kept stopped, over random tables, flows, facts and
/// moments (policy-engine §2, §6). The evaluator decides each flow, and the queue then says what becomes of it.
@Suite("Kept stops: what a program says, over random tables")
struct KeptStopPropertyTests {
    typealias Asked = RandomDecision.Asked
    typealias Bench = KeptStopBench

    /// The flow as it is when the program says nothing of itself: with its own name alone, and in the project the table
    /// has for its session.
    static func silent(_ asked: Asked, _ drawn: RandomDecision) -> Asked {
        var silent = asked
        let known = asked.flow.destination
        silent.flow.destination = FlowDestination(
            names: known.names.filter { $0.source == .flow }, remote: known.remote, direction: known.direction
        )
        if case let .session(session) = asked.flow.actor,
           let recorded = drawn.inputs.sessions.first(where: { $0.root == session.root })
        {
            silent.flow.actor = Self.actor(session, project: recorded.project)
        }
        return silent
    }

    static func actor(_ session: FlowSession, project: Observed<ProjectID>) -> FlowActor {
        .session(try! FlowSession(root: session.root, kind: session.kind, chain: session.chain, project: project))
    }

    /// Names that a program may claim to have a Note rule of the person's fit it.
    static let noted = (0 ..< 4).map { "noted\($0).example" }

    /// Calls `check` for each flow of some random tables, whose policy has a Note rule on each of `noted` as well, for
    /// everyone or for one of the agents in a project.
    static func eachFlow(
        _ count: Int,
        _ check: (inout RandomDecision, PolicyEvaluator, Asked) throws -> Void
    ) throws {
        for seed in FuzzRun(defaultCount: count).seeds {
            var drawn = try RandomDecision(seed: seed)
            let root = drawn.random.pick(drawn.inputs.sessionRoots)
            let evaluator = try drawn.evaluator { policy in
                policy.rules += try! noted.enumerated().map { index, name in
                    try DecisionCase.rule(
                        DecisionCase.host(name), .note, id: 0x900 + index,
                        for: index < 3 ? .everyone : .agentInProject(agent: root.agent, project: Fixture.project)
                    )
                }
            }
            for _ in 0 ..< DecisionPropertyTests.flowsPerTable {
                let asked = drawn.asked()
                try check(&drawn, evaluator, asked)
            }
        }
    }

    /// The same flow with more said: names that only the program or an answer to a lookup gives, as often as not ones
    /// that a rule names, and now and then another project.
    static func claiming(_ silent: Asked, _ drawn: inout RandomDecision) -> Asked {
        var claiming = silent
        let known = silent.flow.destination
        let more = (0 ... drawn.random.below(3)).map { _ in
            Fixture.name(
                drawn.random.chance(2) ? RandomInputs.name(&drawn.random) : drawn.random.pick(Self.noted),
                drawn.random.pick([.tlsClientHello, .tlsClientHello, .dnsAnswer])
            )
        }
        claiming.flow.destination = FlowDestination(
            names: known.names + more, remote: known.remote, direction: known.direction
        )
        if case let .session(session) = silent.flow.actor {
            let others = [Fixture.project, TableFixture.otherProject].map(Observed.known)
            let projects = [session.project, .unknown(.notReported)] + others
            claiming.flow.actor = Self.actor(session, project: drawn.random.pick(projects))
        }
        return claiming
    }

    /// What becomes of a flow on a bench, by the evaluator of the bench.
    static func fate(_ asked: Asked, _ bench: inout Bench) -> (fate: Bench.Fate, decision: Decision) {
        let decision = DecisionLooseningTests.decide(bench.evaluator, asked)
        return (bench.fate(of: asked.flow, decision), decision)
    }

    /// A bench on which the person kept a flow like this one stopped.
    static func kept(_ asked: Asked, _ evaluator: PolicyEvaluator) throws -> Bench {
        var bench = Bench(evaluator)
        try bench.keep(asked.flow.destination, from: asked.flow.actor, isBrowser: asked.flow.historyIsNotKept)
        return bench
    }

    @Test func `a flow the person kept stopped is stopped whatever the program says of it`() throws {
        var met = (stopped: 0, notItsReason: 0)
        try Self.eachFlow(150) { drawn, evaluator, asked in
            let silent = Self.silent(asked, drawn)
            var bench = try Self.kept(silent, evaluator)
            let before = Self.fate(silent, &bench)
            for _ in 0 ..< 3 {
                let claiming = Self.claiming(silent, &drawn)
                let after = Self.fate(claiming, &bench)
                #expect(
                    after.fate >= before.fate,
                    "seed \(drawn.seed): \(before.decision.summary) became \(after.decision.summary): \(claiming.flow)"
                )
                guard before.fate == .isStopped, !after.decision.verdict.isStricter(than: .note) else { continue }
                met.stopped += 1
                met.notItsReason += after.decision.reason.isPersonsWord ? 1 : 0
            }
        }
        // A run chosen by hand may be too short to meet both.
        guard FuzzRun(defaultCount: 150).count >= 150 else { return }
        #expect(met.stopped > 300 && met.notItsReason > 30, "\(met)")
    }

    @Test func `what a program said when it was held never makes less of what was kept stopped`() throws {
        var otherTarget = 0
        try Self.eachFlow(150) { drawn, evaluator, asked in
            let silent = Self.silent(asked, drawn)
            let held = Self.claiming(silent, &drawn)
            var plain = try Self.kept(silent, evaluator)
            var claimed = try Self.kept(held, evaluator)
            otherTarget += HoldTarget(held.flow.destination) == HoldTarget(silent.flow.destination) ? 0 : 1
            for retry in [silent, held, Self.claiming(silent, &drawn)] {
                let before = Self.fate(retry, &plain)
                #expect(
                    Self.fate(retry, &claimed).fate >= before.fate,
                    "seed \(drawn.seed): \(before.decision.summary), held as \(held.flow), retried as \(retry.flow)"
                )
            }
        }
        guard FuzzRun(defaultCount: 150).count >= 150 else { return }
        #expect(otherTarget > 100, "\(otherTarget)")
    }

    /// Left to wait, such a hold ends by the default if nobody comes to it, and an app's then passes.
    @Test func `an answer on the prompt ends each hold that waits for the same flow, whatever was said of it`() throws {
        var apart = 0
        try Self.eachFlow(100) { drawn, _, asked in
            let silent = Self.silent(asked, drawn)
            let flows = [silent, Self.claiming(silent, &drawn), Self.claiming(silent, &drawn)]
            for named in flows.indices {
                var bench = HoldBench()
                let holds = try flows.map { one in
                    try bench.wait(bench.flow(
                        one.flow.actor, to: one.flow.destination, isBrowser: one.flow.historyIsNotKept
                    ))
                }
                apart += Set(flows.map { HoldTarget($0.flow.destination) }).count - 1
                bench.answer(holds[named], .keepStopped)
                #expect(bench.queue.prompt == nil, "seed \(drawn.seed), answer \(named): \(flows.map(\.flow))")
            }
        }
        guard FuzzRun(defaultCount: 100).count >= 100 else { return }
        #expect(apart > 100, "\(apart)")
    }
}
