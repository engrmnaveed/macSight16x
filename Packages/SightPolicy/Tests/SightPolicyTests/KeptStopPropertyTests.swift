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

    static func actor(
        _ session: FlowSession,
        project: Observed<ProjectID>,
        chainIsCut: Bool = false
    ) -> FlowActor {
        let known = session.chain
        let chain = SessionChain(
            sessions: known.sessions, leftOut: known.leftOut, isComplete: known.isComplete && !chainIsCut
        )
        return .session(try! FlowSession(root: session.root, kind: session.kind, chain: chain, project: project))
    }

    /// Names that a program may claim to have a Note rule of the person's fit it.
    static let noted = (0 ..< 4).map { "noted\($0).example" }
}

extension KeptStopPropertyTests {
    /// The table and its evaluator belong to one seed. Few flows need the same policy without grants.
    struct Evaluators {
        private let drawn: RandomDecision
        let table: DecisionTable
        let whole: PolicyEvaluator
        private(set) lazy var plain: TableReference = .init(table)
        private var twin: PolicyEvaluator?

        init(_ drawn: RandomDecision) throws {
            self.drawn = drawn
            table = try KeptStopPropertyTests.table(drawn)
            whole = PolicyEvaluator(table)
        }

        mutating func withoutGrants() throws -> PolicyEvaluator {
            if let twin {
                return twin
            }
            let evaluator = try PolicyEvaluator(KeptStopPropertyTests.table(drawn) { $0.grants = [] })
            twin = evaluator
            return evaluator
        }
    }

    /// The second reading of a kept stop must be independent of every grant, also when it reuses the table.
    @Test func `the evaluator asked without grants keeps none of the original grants`() throws {
        let grants = [
            DecisionCase.grant("paste.example"),
            DecisionCase.grant("paste.example", id: 2, for: .actor(Fixture.agentActor)),
        ]
        let policy = DecisionCase.policy(scopes: [DecisionCase.scope(alwaysAsk: [.anywhere])], grants: grants)
        let inputs = RandomInputs(
            policy: policy, classes: TableFixture.classes, sessions: [DecisionCase.session()], history: .none
        )
        var evaluators = try Evaluators(RandomDecision(seed: 0, inputs: inputs))
        let flow = SignalCase.flow(Fixture.named("paste.example"), from: .session(DecisionCase.session()))
        let signals = evaluators.whole.signals(for: flow, facts: SignalCase.quiet)
        let now = EvaluationMoment(time: DecisionCase.now)
        #expect(evaluators.whole.decide(flow, signals, at: now).reason == .grant)
        for _ in 0 ..< 2 {
            let twin = try evaluators.withoutGrants()
            #expect(twin.table.grants.isEmpty)
            #expect(twin.decide(flow, signals, at: now).verdict == .hold)
        }
    }

    /// A random table whose policy has a Note rule on each of `noted` as well, for everyone or for one of the agents in
    /// a project; and with another change, if one is given.
    static func table(
        _ drawn: RandomDecision,
        changing change: (inout Policy) -> Void = { _ in }
    ) throws -> DecisionTable {
        let roots = drawn.inputs.sessionRoots
        let agent = roots[Int(drawn.seed % UInt64(roots.count))].agent
        return try drawn.table { policy in
            policy.rules += try! noted.enumerated().map { index, name in
                try DecisionCase.rule(
                    DecisionCase.host(name), .note, id: 0x900 + index,
                    for: index < 3 ? .everyone : .agentInProject(agent: agent, project: Fixture.project)
                )
            }
            change(&policy)
        }
    }

    /// Calls `check` for each flow of some random tables.
    static func eachFlow(
        _ count: Int,
        _ check: (inout RandomDecision, inout Evaluators, Asked) throws -> Void
    ) throws {
        for seed in FuzzRun(defaultCount: count).seeds {
            var drawn = try RandomDecision(seed: seed)
            var evaluators = try Evaluators(drawn)
            for _ in 0 ..< DecisionPropertyTests.flowsPerTable {
                let asked = drawn.asked()
                try check(&drawn, &evaluators, asked)
            }
        }
    }

    /// The same flow with more said: names that only the program or an answer to a lookup gives, as often as not ones
    /// that a rule names, and now and then another project, or that not all the sessions around its own are known.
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
            claiming.flow.actor = Self.actor(
                session, project: drawn.random.pick(projects), chainIsCut: drawn.random.chance(4)
            )
        }
        return claiming
    }

    /// Whether the person's own words surely let a flow through as it is, with nothing claimed: `silent` is that flow,
    /// and `claiming` the same one as it went through.
    ///
    /// The decision on it may say so itself. It may also rest on something else, and two things hide the word then. A
    /// live grant gives the reason before a scope is asked, and is their word on its own destination only. And where
    /// one rule notes the flow and another a session around it, the outer one is named. So the evaluator is asked again
    /// without the grants. And the rule that let the flow through once it claimed something counts, where it did so
    /// without the help of a grant and covers the flow with nothing claimed as well (`isCovered(_:byRuleOf:_:)`).
    ///
    /// **What it excuses.** Any word that covers the flow, also an older one and an entry of the registry's default
    /// scope, as the evaluator does. A table has one policy, so nothing here can tell whether a word is later than the
    /// answer. Where that comes to count (`docs/decisions.md` #159), this exception has to change with the rule.
    ///
    /// **What it can still report.** A flow the rule covers, where a grant answers the Hold of a session around it: the
    /// question without the grants says no. Whether such a grant may help is open too, so it is not excused. It took
    /// 4,000 flows of one table to meet a few, and 20,000 tables with 40 flows each met none.
    static func isCovered(_ silent: Asked, as claiming: Asked, _ evaluators: inout Evaluators) throws -> Bool {
        let now = EvaluationMoment(time: silent.moment.time)
        let (asked, claimed) = (Self.asked(silent, at: now), Self.asked(claiming, at: now))
        let whole = evaluators.whole
        let withoutGrants = try evaluators.withoutGrants()
        if DecisionLooseningTests.decide(whole, silent).outweighsKeepStopped
            || DecisionLooseningTests.decide(withoutGrants, asked).outweighsKeepStopped
        {
            return true
        }
        let after = DecisionLooseningTests.decide(whole, claiming)
        guard after.reason == .rule, after.isConfirmed,
              DecisionLooseningTests.decide(withoutGrants, claimed).outweighsKeepStopped
        else { return false }
        return isCovered(silent, byRuleOf: after, &evaluators)
    }

    /// Whether the rule that gave a decision surely covers a flow's own session, and no session around that one is held
    /// to more than the rule gives. The plain reading says so of each session by itself, with all that the table has
    /// for it: one around the flow may go through by a rule or a scope of its own.
    private static func isCovered(_ flow: Asked, byRuleOf decision: Decision, _ evaluators: inout Evaluators) -> Bool {
        let table = evaluators.table
        let plain = evaluators.plain
        let members = plain.members(flow.flow.actor)
        let asked = TableReference.Asked(
            destination: flow.flow.destination,
            signals: evaluators.whole.signals(for: flow.flow, facts: flow.facts),
            moment: flow.moment,
            own: members[0],
            project: nil,
            mode: table.header.mode,
            isBrowsers: false
        )
        let isSure = table.rules.enumerated().contains { place, rule in
            RuleID(rawValue: rule.id) == decision.rule
                && plain.turn(place, rule, members[0], asked.destination)?.finding.isConfirmed == true
        }
        return isSure && members.dropFirst().allSatisfy { member in
            !plain.answer(member, asked).finding.verdict.isStricter(than: decision.verdict)
        }
    }

    /// The same flow, asked about at another moment.
    private static func asked(_ asked: Asked, at moment: EvaluationMoment) -> Asked {
        Asked(flow: asked.flow, facts: asked.facts, moment: moment)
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
        var met: [String: Int] = [:]
        try Self.eachFlow(150) { drawn, evaluators, asked in
            let silent = Self.silent(asked, drawn)
            var bench = try Self.kept(silent, evaluators.whole)
            let before = Self.fate(silent, &bench)
            for _ in 0 ..< 3 {
                let claiming = Self.claiming(silent, &drawn)
                let after = Self.fate(claiming, &bench)
                if after.fate < before.fate {
                    met["covered", default: 0] += 1
                    #expect(
                        try Self.isCovered(silent, as: claiming, &evaluators), """
                        seed \(drawn.seed): \(before.decision.summary) became \(after.decision.summary): \
                        \(claiming.flow)
                        """
                    )
                }
                guard after.fate == .isStopped, !after.decision.verdict.isStricter(than: .note) else { continue }
                met["stopped", default: 0] += 1
                met["not by its reason", default: 0] += after.decision.reason.isPersonsWord ? 1 : 0
            }
        }
        // A run chosen by hand may be too short to meet both.
        guard FuzzRun(defaultCount: 150).count >= 150 else { return }
        let stopped = met["stopped", default: 0]
        #expect(stopped > 300 && met["not by its reason", default: 0] > 30, "\(met)")
        #expect(met["covered", default: 0] * 100 < stopped, "\(met)")
    }

    @Test func `what a program said when it was held never makes less of what was kept stopped`() throws {
        var otherTarget = 0
        try Self.eachFlow(150) { drawn, evaluators, asked in
            let silent = Self.silent(asked, drawn)
            let held = Self.claiming(silent, &drawn)
            var plain = try Self.kept(silent, evaluators.whole)
            var claimed = try Self.kept(held, evaluators.whole)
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

    /// The address is where a flow goes, and the name is what the program asked for. Only a sure word of the person's,
    /// on that name or on the address itself, lets it through.
    ///
    /// **What it is silent about.** A flow that a live grant lets through is left out. Now and then that grant is for
    /// the name. Far more often it is an older one for the very address that was kept stopped, which the evaluator and
    /// the queue let free every name there. A real prompt hardly comes to that: such a grant answers the Hold before
    /// anyone is asked, and one given later ends the stop. Here it does, since the stop is put into the queue by hand.
    /// So this says nothing of whether an older grant may free a name at a kept address. That is for the change that
    /// `docs/decisions.md` #159 asks for, and this test has to change with it.
    @Test func `a flow to an address the person kept stopped is stopped by whatever name it goes there`() throws {
        var met: [String: Int] = [:]
        try Self.eachFlow(150) { drawn, evaluators, asked in
            var bare = Self.silent(asked, drawn)
            let known = bare.flow.destination
            guard known.address != nil else { return }
            bare.flow.destination = FlowDestination(names: [], remote: known.remote, direction: known.direction)
            var bench = try Self.kept(bare, evaluators.whole)
            for _ in 0 ..< 3 {
                var named = bare
                let own = drawn.random.chance(2) ? RandomInputs.name(&drawn.random) : drawn.random.pick(Self.noted)
                named.flow.destination = FlowDestination(
                    names: [Fixture.name(own)], remote: known.remote, direction: known.direction
                )
                let retry = drawn.random.chance(2) ? named : Self.claiming(named, &drawn)
                let (fate, decision) = Self.fate(retry, &bench)
                met["\(fate)", default: 0] += decision.verdict.isStricter(than: .note) ? 0 : 1
                guard fate != .isStopped, !decision.isByGrant else { continue }
                #expect(
                    try [named, bare].contains { try Self.isCovered($0, as: retry, &evaluators) },
                    "seed \(drawn.seed): \(decision.summary): \(retry.flow)"
                )
            }
        }
        guard FuzzRun(defaultCount: 150).count >= 150 else { return }
        #expect(met["isStopped", default: 0] > 300 && met["isAskedAbout"] == nil, "\(met)")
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
