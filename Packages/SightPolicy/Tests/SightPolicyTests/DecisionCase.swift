// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// Small policies and flows for the tests of the evaluator's decisions, on the fixture's knowledge base and registry.
///
/// The fixture's agent works in the fixture's project and, given no scope of its own, is on the Coding agent preset.
/// `unlisted` is an agent the registry does not know, so it has no scope until a policy gives it one.
enum DecisionCase {
    /// A verdict and its reason.
    typealias Answer = Decision.InGuard

    static let unlisted = AgentKey(rawValue: "unlisted-agent")
    static let unlistedActor = try! ActorRef.agent(key: unlisted)

    /// A minute after the fixture's grants were issued.
    static let now = TableFixture.issued.adding(microseconds: 60 * PolicyTime.microsecondsPerSecond)

    static func session(
        _ root: SessionRoot = Fixture.root,
        inside outer: [SessionRoot] = [],
        project: ProjectID? = Fixture.project,
        kind: FlowActor.AgentKind = .agent,
        leftOut: Int = 0,
        isComplete: Bool = true
    ) -> FlowSession {
        try! FlowSession(
            root: root,
            kind: kind,
            chain: SessionChain(sessions: outer, leftOut: leftOut, isComplete: isComplete),
            project: project.map(Observed.known) ?? .unknown(.notReported)
        )
    }

    static func policy(
        _ mode: Mode = .guard,
        scopes: [Scope] = [],
        rules: [Rule] = [],
        grants: [Grant] = [],
        paused: [ActorRef] = [],
        allAgentsPaused: Bool = false
    ) -> Policy {
        Policy(
            generation: 1,
            mode: mode,
            scopes: scopes,
            rules: rules,
            grants: grants,
            paused: Policy.Paused(actors: paused, allAgents: allAgentsPaused),
            settings: .standard
        )
    }

    /// A rule for everyone, unless another subject is given.
    static func rule(
        _ target: ScopeEntry.Target,
        _ verdict: Verdict,
        id: Int = 1,
        for subject: RuleSubject = .everyone
    ) -> Rule {
        Rule(id: TableFixture.ruleID(id), subject: subject, destination: ScopeEntry(target), verdict: verdict)
    }

    static func host(_ text: String) -> ScopeEntry.Target {
        .host(Fixture.domain(text))
    }

    /// A scope with nothing on its lists but what is given.
    static func scope(
        _ id: Int = 1,
        owner: ActorRef = Fixture.agentActor,
        project: ProjectID? = nil,
        never: [ScopeEntry.Target] = [],
        alwaysAsk: [ScopeEntry.Target] = [],
        mayReach: [ScopeEntry.Target] = [],
        onNew: OnNew = .scored
    ) -> Scope {
        Scope(
            id: TableFixture.scopeID(id),
            owner: owner,
            project: project,
            mayReach: mayReach.map { ScopeEntry($0) },
            alwaysAsk: alwaysAsk.map { ScopeEntry($0) },
            never: never.map { ScopeEntry($0) },
            onNew: onNew,
            preset: .custom
        )
    }

    /// A grant for the fixture's session, unless another subject is given, for an hour.
    static func grant(
        _ host: String,
        id: Int = 1,
        for subject: Grant.Subject = Fixture.grantSession,
        kind: Grant.Kind = .untilTime
    ) -> Grant {
        try! Grant(
            id: TableFixture.grantID(id),
            subject: subject,
            destination: .host(Fixture.domain(host)),
            kind: kind,
            issued: TableFixture.issued,
            expires: TableFixture.issued.adding(microseconds: 3600 * PolicyTime.microsecondsPerSecond)
        )
    }

    /// The evaluator of a policy, where the table knows these sessions.
    static func evaluator(
        _ policy: Policy,
        sessions: [FlowSession] = [session()],
        history: DestinationHistory = .none
    ) -> PolicyEvaluator {
        PolicyEvaluator(table(policy, sessions: sessions, history: history))
    }

    static func table(
        _ policy: Policy,
        sessions: [FlowSession],
        history: DestinationHistory = .none
    ) -> DecisionTable {
        try! TableFixture.compiler.compile(policy, sessions: sessions, history: history)
    }

    /// The decision on a flow of the fixture's session, unless another actor is given, with the signals it has.
    static func decide(
        _ destination: FlowDestination,
        from actor: FlowActor = .session(session()),
        under policy: Policy,
        sessions: [FlowSession] = [session()],
        history: DestinationHistory = .none,
        moment: EvaluationMoment = EvaluationMoment(time: now)
    ) -> Decision {
        let evaluator = evaluator(policy, sessions: sessions, history: history)
        let flow = SignalCase.flow(destination, from: actor)
        return evaluator.decide(flow, evaluator.signals(for: flow, facts: SignalCase.quiet), at: moment)
    }

    /// Signals that add up to a score, with a newness for the actor that adds nothing to it.
    static func signals(score: Int, newForActor: Newness = .notNew) -> FlowSignals {
        precondition((0 ... 6).contains(score) && newForActor != .new)
        return FlowSignals(
            autonomy: [2, 5, 6].contains(score) ? .agent : nil,
            newForActor: newForActor,
            newForMac: .notNew,
            historyIsWhole: true,
            movesDataOut: score >= 3,
            bareAddress: nil,
            unrecognized: [1, 4, 6].contains(score) ? .noService : nil,
            sentBytes: .known(0),
            upload: nil,
            unusualPort: nil,
            localDevices: nil,
            isAway: false,
            lowering: nil
        )
    }
}

extension Decision {
    /// The verdict and its reason, without the rest.
    var answer: InGuard {
        InGuard(verdict: verdict, reason: reason)
    }

    /// The parts that are there, short enough to read in a failure.
    var summary: String {
        let parts: [String?] = [
            "\(verdict) \(reason)", isConfirmed ? nil : "claimed",
            rule.map { "rule \($0.rawValue.uuidString.suffix(5))" },
            grant.map { "grant \($0.rawValue.uuidString.suffix(5))" },
            scope.map { "scope \($0.rawValue.uuidString.suffix(5))" }, onNew.map { "new: \($0)" },
            outer.map { "outer \($0.root.process.pid) \($0.reason)" },
            inGuard.map { "in Guard \($0.verdict) \($0.reason)" },
        ]
        return parts.compactMap(\.self).joined(separator: ", ")
    }
}
