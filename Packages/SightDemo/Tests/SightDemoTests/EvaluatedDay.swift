// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import SightPolicy
import Testing

/// The sample day as the policy evaluator is asked about it: each connection as the filter would give it, on a table
/// compiled from the day's own policy, with the sessions that ran and what had been reached when it began.
///
/// Demo mode states what was decided (`DemoPolicy.decision(of:through:)`) and runs no evaluator, so the tests are where
/// the two meet. Nothing the evaluator is given here is read from what the day states of a verdict, a reason or a
/// signal.
struct EvaluatedDay {
    /// One connection as the evaluator is asked about it, at its start.
    struct Asked {
        let connection: ConnectionID
        /// The actor behind it, as the tests call one in its session (`DemoScenarioTests.label`).
        let actor: String
        /// The host it went to, or `nil` where it had none.
        let host: String?
        /// Whose it is, where it went and when, for a failure's text.
        let label: String
        let start: Date
        let key: FlowKey
    }

    /// What a table is compiled from, besides the policy, at one moment of the day.
    private struct Situation: Hashable {
        let sessions: [FlowSession]
        let history: DestinationHistory
    }

    let scenario: DemoScenario
    let demo: DemoPolicy
    let review: DemoReview
    /// Every connection of the day: the scenario's, then another account's.
    let asked: [Asked]
    /// Which session each process of an agent's or the bot's is the first of.
    private let sessions: [ProcessKey: SessionID]
    /// The day's own policy, or that policy changed.
    private let policy: AdmittedPolicy
    private let evaluators: [Situation: PolicyEvaluator]

    /// The day the other tests read, on its own policy.
    static func standard() throws -> EvaluatedDay {
        try made.get()
    }

    private static let made = Result { try EvaluatedDay() }

    /// The day of a scenario, on its own policy or on that policy changed.
    init(
        scenario: DemoScenario = Day.scenario,
        changing change: (inout Policy) throws -> Void = { _ in }
    ) throws {
        let activity = try Activity.make(scenario: scenario)
        self.scenario = scenario
        demo = try SampleDayPolicy.make(activity, scenario: scenario)
        review = try SampleDayReview.make(activity, scenario: scenario)
        sessions = Dictionary(uniqueKeysWithValues: activity.attribution.actors.compactMap { facts in
            facts.session.map { (facts.root.key, $0) }
        })
        var changed = demo.admitted.policy
        try change(&changed)
        policy = try AdmittedPolicy(changed)
        asked = try Self.connections(scenario, review)
            + Self.otherAccountConnections(activity.inputs(through: scenario.now))
        var evaluators: [Situation: PolicyEvaluator] = [:]
        for start in Set(asked.map(\.start)) {
            let situation = Situation(sessions: review.sessions(at: start), history: demo.history(before: start))
            if evaluators[situation] == nil {
                evaluators[situation] = try Self.evaluator(review.compiler, policy, situation)
            }
        }
        self.evaluators = evaluators
    }

    private static func evaluator(
        _ compiler: PolicyCompiler,
        _ policy: AdmittedPolicy,
        _ situation: Situation
    ) throws -> PolicyEvaluator {
        let table = try compiler.compile(
            policy,
            generation: policy.policy.generation,
            sessions: situation.sessions,
            history: situation.history
        )
        return PolicyEvaluator(table)
    }

    // MARK: - Asking

    /// One moment of the day for each table it has, in time order: the first moment a connection was asked on it.
    var moments: [Date] {
        var seen: Set<Situation> = []
        return Set(asked.map(\.start)).sorted().filter { moment in
            seen.insert(Situation(sessions: review.sessions(at: moment), history: demo.history(before: moment)))
                .inserted
        }
    }

    /// Whether the table of a moment has the session a connection was made in. One made in no session needs none.
    func hasSession(of asked: Asked, at moment: Date) -> Bool {
        guard case let .session(session) = asked.key.actor else { return true }
        return review.sessions(at: moment).contains(session)
    }

    /// The scope of the session a connection was made in, or `nil` for one made in none.
    func scope(of asked: Asked) -> Scope? {
        guard case let .session(session) = asked.key.actor else { return nil }
        return sessions[session.root.process].flatMap { demo.scope(of: $0) }
    }

    /// The one connection of the day to a host.
    func connection(to host: String) throws -> Asked {
        let reached = asked.filter { $0.host == host }
        try #require(reached.count == 1)
        return reached[0]
    }

    /// What the day states about a connection as it began.
    func stated(_ asked: Asked) throws -> DecisionFacts {
        try #require(demo.decision(of: asked.connection, through: asked.start), "\(asked.label)")
    }

    /// What the evaluator gives a connection as it began, with nothing sent yet, or as it would have been given on the
    /// table and at the time of another moment, or once it had sent some bytes.
    func evaluation(of asked: Asked, at moment: Date? = nil, sent: UInt64 = 0) throws -> Evaluation {
        try evaluation(of: asked.key, at: moment ?? asked.start, sent: sent)
    }

    /// What the evaluator gives any flow on the table of a moment the day has one for (`moments`).
    func evaluation(of key: FlowKey, at moment: Date, sent: UInt64 = 0) throws -> Evaluation {
        let situation = Situation(sessions: review.sessions(at: moment), history: demo.history(before: moment))
        return try Self.evaluate(key, at: moment, sent: sent, #require(evaluators[situation]))
    }

    /// What the evaluator gives any flow on a table of its own, made of the day's policy, these sessions and this
    /// history.
    func evaluation(
        of key: FlowKey,
        at moment: Date,
        sessions: [FlowSession],
        history: DestinationHistory
    ) throws -> Evaluation {
        try Self.evaluate(
            key,
            at: moment,
            sent: 0,
            Self.evaluator(review.compiler, policy, Situation(sessions: sessions, history: history))
        )
    }

    /// No sample connection goes to a device on the local network. The day says nothing of the screen or of when
    /// somebody last used the Mac, so neither is known.
    private static func evaluate(
        _ key: FlowKey,
        at moment: Date,
        sent: UInt64,
        _ evaluator: PolicyEvaluator
    ) -> Evaluation {
        evaluator.evaluate(
            key,
            facts: SignalFacts(
                sentBytes: .known(sent),
                localDevicesInLastMinute: .known(0),
                screenIsLocked: .unknown(.notReported),
                idleTime: .unknown(.notReported)
            ),
            at: EvaluationMoment(time: DemoReview.moment(moment).wall)
        )
    }
}

extension FlowActor {
    /// Whether an agent's or a bot's session is behind a flow, or `nil` for any other actor.
    var sessionKind: AgentKind? {
        if case let .session(session) = self {
            return session.kind
        }
        return nil
    }
}

// MARK: - Who and where

private extension EvaluatedDay {
    /// The scenario's connections, each with the name, the far end and the direction its provider reports. A browser's
    /// too: where it connected is not kept, but the filter sees it.
    static func connections(_ scenario: DemoScenario, _ review: DemoReview) throws -> [Asked] {
        let processes = Dictionary(uniqueKeysWithValues: scenario.processes.map { ($0.key, $0) })
        func account(_ key: ProcessKey) throws -> AccountKind {
            try AccountKind(
                userID: #require(processes[key]).ownerUserID,
                login: .unknown(.notReported),
                personUserID: DemoScenario.personUserID
            )
        }
        return try scenario.connections.map { connection in
            let process = try #require(connection.process.knownValue)
            let actor = try #require(scenario.actor(of: process))
            let root = try #require(actor.processes.first)
            let label = DemoScenarioTests.label(actor)
            let host = connection.hostName.knownValue
            let session = review.sessions(at: connection.firstSeen).first { $0.root.process == root }
            return try Asked(
                connection: connection.id,
                actor: label,
                host: host?.name.untrusted,
                label: "\(label) to \(host?.name.untrusted ?? "an address") at "
                    + Day.formatter.clockTimeWithSeconds(connection.firstSeen),
                start: connection.firstSeen,
                key: FlowKey(
                    actor: flowActor(actor.kind, session),
                    destination: FlowDestination(
                        names: host.map { [$0] } ?? [],
                        remote: connection.remote,
                        direction: connection.direction
                    ),
                    transport: connection.transport,
                    historyIsNotKept: SampleDay.actorRows.contains { $0.name == label && $0.isBrowser },
                    isOtherAccount: OtherAccountRule.isOtherAccount(
                        account(process),
                        sessions: session == nil ? [] : [account(root)],
                        sessionsAreAllKnown: true
                    )
                )
            )
        }
    }

    /// Who is behind a connection: the session of the agent or the bot that ran as it began, macOS, or a program with
    /// no signature, since the sample programs have none.
    static func flowActor(_ kind: DemoActor.Kind, _ session: FlowSession?) throws -> FlowActor {
        switch kind {
        case .agent, .bot: try .session(#require(session, "an agent connected with no session"))
        case .app: .app(signature: nil)
        case .possibleAgent: .possibleAgent(signature: nil)
        case .system: .system(strength: .observed)
        }
    }

    /// Another account's connections, from the timeline's records, which are all there is of them: a program in no
    /// session, of another person's login, and an address with no name.
    static func otherAccountConnections(_ inputs: [BurstGrouper.Input]) -> [Asked] {
        var seen: Set<ConnectionID> = []
        return Activity.otherAccountRecords(inputs).filter { seen.insert($0.id).inserted }.map { record in
            Asked(
                connection: record.id,
                actor: "another account's program",
                host: nil,
                label: "another account's program",
                start: record.firstSeen,
                key: FlowKey(
                    actor: .program,
                    destination: FlowDestination(names: [], remote: record.remote, direction: record.direction),
                    transport: .tcp,
                    historyIsNotKept: false,
                    isOtherAccount: OtherAccountRule.isOtherAccount(
                        .anotherLogin,
                        sessions: [],
                        sessionsAreAllKnown: true
                    )
                )
            )
        }
    }
}
