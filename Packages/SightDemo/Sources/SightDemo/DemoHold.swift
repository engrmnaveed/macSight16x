// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightExplain
import SightNet
import SightPolicy

/// The sample day at 09:40:13, six seconds into its one hold, for the hold prompt of demo mode (`--demo-hold`;
/// docs/engineering/views.md §12.14): the queue in which the hold waits, the policy it waits under, and the words of
/// its prompt.
///
/// The queue is the caller's own copy. What an answer does to it changes nothing of the sample day, whose other screens
/// stand at 09:40:13 with the hold waiting. It reads nothing of the Mac and no clock: the caller says how much time has
/// passed since.
public struct DemoHold: Sendable {
    /// The holds as they stood then. One waits, with 0:24 left.
    public let queue: HoldQueue

    /// The policy in force.
    public let policy: AdmittedPolicy

    /// What the policy is compiled with, and an answer worked out with. For demo mode only: live mode never has the
    /// sample services.
    public let compiler: PolicyCompiler

    private let scenario: DemoScenario
    private let activity: DemoActivity
    private let sample: DemoPolicy
    private let sessions: [FlowSession]
    private let asked: Date

    /// The moment, six seconds into the hold, at which the copy guide sets its screens about it.
    public static func asked(in scenario: DemoScenario) -> Date {
        scenario.dayStart.addingTimeInterval(9 * 3600 + 40 * 60 + 13)
    }

    /// Makes the hold, or refuses sample tables that are broken. `activity` must be made of `scenario`, and `registry`
    /// be the one it was made with.
    public init(
        scenario: DemoScenario,
        activity: DemoActivity,
        registry: AgentRegistry
    ) throws(DemoPolicyRefusal) {
        let asked = Self.asked(in: scenario)
        let sample = try DemoPolicy(scenario: scenario, activity: activity)
        // No table made here is sent anywhere, so none has to say which file its registry was read from.
        let review = try DemoReview(
            scenario: scenario, activity: activity, policy: sample, registry: registry, registryIdentity: .none
        )
        queue = review.holds(through: asked)
        guard queue.prompt != nil else { throw .incompleteRecord }
        policy = sample.admitted
        compiler = review.compiler
        sessions = review.sessions(at: asked)
        self.scenario = scenario
        self.activity = activity
        self.sample = sample
        self.asked = asked
    }

    /// The demo's moment once some time has passed since 09:40:13.
    public func moment(after passed: Duration) -> HoldMoment {
        let start = DemoReview.moment(asked)
        let (seconds, attoseconds) = passed.components
        let microseconds = seconds * PolicyTime.microsecondsPerSecond + attoseconds / 1_000_000_000_000
        return HoldMoment(steady: start.steady + microseconds, wall: start.wall.adding(microseconds: microseconds))
    }

    /// Compiles the policy, or one an answer changed it to, with the sessions and the history of 09:40:13.
    public func compile(_ policy: AdmittedPolicy, generation: UInt64) throws(CompileRefusal) -> DecisionTable {
        try compiler.compile(
            policy, generation: generation, sessions: sessions, history: sample.history(before: asked)
        )
    }

    /// The words of a prompt of the queue's, or `nil` for one that is of no sample connection.
    public func words(of prompt: HoldPrompt, context: SentenceContext) -> HoldText? {
        guard case let .session(session) = prompt.first.key.actor,
              let project = scenario.actor(of: session.root.process)?.project,
              let decision = sample.decision(of: prompt.first.flow, through: asked),
              let record = record(of: prompt.first.flow)
        else { return nil }
        return try? HoldText(
            HoldPromptFacts(
                prompt: prompt,
                subject: record.subject,
                tool: record.tool,
                project: .known(project),
                decision: decision
            ),
            compiler: compiler,
            knowledgeBase: activity.knowledgeBase,
            context: context
        )
    }

    /// The connection as the timeline has it.
    private func record(of flow: ConnectionID) -> ConnectionActivity? {
        activity.inputs(through: asked).reversed().lazy.compactMap { input in
            if case let .connection(record) = input, record.id == flow {
                record
            } else {
                nil
            }
        }.first
    }
}
