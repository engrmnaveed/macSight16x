// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightPolicy

/// The sample day's one hold and what waits in review, at any moment of the day (M3-04).
///
/// Both are the policy engine's own: a `HoldQueue` that is given the sample flows as the filter would give them, and a
/// `ReviewQueue` with the items those flows and that hold leave. So the prompt, its countdown and choices, the cards
/// and what each offers are worked out as in the live product, and a copy of either can be acted on. What is stated is
/// only what goes in: which flow was noted, held or stopped (`SamplePolicy`, `SampleDay.earlierStops`), and that the
/// person kept the held one stopped at 09:40:31.
///
/// It reads nothing of the Mac and no clock: the caller passes the moment.
public struct DemoReview: Sendable {
    /// What the sample policy is compiled with, and an action on the queue worked out with: the registry the caller
    /// passed and the demo's knowledge base. For demo mode only: live mode never has the sample services.
    public let compiler: PolicyCompiler

    /// Each agent's and bot's session, with the process it runs from, in the scenario's order.
    private let sessions: [(root: ObservedProcess, session: FlowSession)]

    /// The two queues before anything was given to them.
    private let empty: DemoReviewStage

    /// The two queues as they stood from each moment something was given to them, in time order.
    private let stages: [Timed<DemoReviewStage>]

    /// Makes the sample day's hold and queue, or refuses sample tables that are broken. `activity` must be made of
    /// `scenario`, and `policy` of both. `registryIdentity` says which file `registry` was read from.
    public init(
        scenario: DemoScenario,
        activity: DemoActivity,
        policy: DemoPolicy,
        registry: AgentRegistry,
        registryIdentity: DataIdentity
    ) throws(DemoPolicyRefusal) {
        do {
            compiler = try PolicyCompiler(
                registry: registry,
                registryIdentity: registryIdentity,
                knowledgeBase: activity.knowledgeBase,
                knowledgeBaseDigest: SampleDay.knowledgeBaseDigest
            )
        } catch {
            throw .policy(error)
        }
        var sessions: [(root: ObservedProcess, session: FlowSession)] = []
        var actors: [ActorID: FlowSession] = [:]
        for facts in activity.attribution.actors {
            guard let scope = policy.scope(of: facts.actor.id) else { continue }
            guard let root = facts.root else { throw .incompleteRecord }
            let session = try Self.session(of: facts, from: root.key, scope: scope)
            sessions.append((root, session))
            actors[facts.actor.id] = session
        }
        self.sessions = sessions
        empty = DemoReviewStage(settings: policy.admitted.policy.settings)

        let events = try Self.earlierStops(scenario, activity.attribution, policy)
            + Self.events(scenario, activity, sessions: actors)
        var stage = empty
        var stages: [Timed<DemoReviewStage>] = []
        for event in DemoReplay.inTimeOrder(events) {
            try stage.take(event)
            stages.append(Timed(time: event.time, event: stage))
        }
        self.stages = stages
    }

    /// The holds as they stood at a moment: the one hold from 09:40:07 until the person kept it stopped at 09:40:31,
    /// and from then on nothing that waits, with its retries still stopped.
    public func holds(through moment: Date) -> HoldQueue {
        stage(at: moment).holds
    }

    /// What waited in review at a moment. At 10:02 that is three things: a stop of the day before, a note at 09:26 and
    /// the hold.
    public func queue(through moment: Date) -> ReviewQueue {
        stage(at: moment).review
    }

    /// The agents' and bots' sessions that run at a moment, as the policy is compiled with them, in the scenario's
    /// order.
    public func sessions(at moment: Date) -> [FlowSession] {
        sessions.filter { DemoAttribution.isRunning($0.root, at: moment) }.map(\.session)
    }

    /// What the queue's cards are read with, and an action on it worked out with, at a moment.
    public func context(at moment: Date) -> ReviewContext {
        ReviewContext(moment: Self.moment(moment).wall, sessions: sessions(at: moment), compiler: compiler)
    }

    /// A moment of the sample day as a hold is timed. Demo time is both its clocks, so they never drift apart and
    /// neither is ever set back. A date out of a clock's range is its first or last moment.
    public static func moment(_ date: Date) -> HoldMoment {
        let microseconds = (date.timeIntervalSince1970 * Double(PolicyTime.microsecondsPerSecond)).rounded()
        let reading = Int64(exactly: microseconds) ?? (microseconds > 0 ? .max : .min)
        return HoldMoment(steady: reading, wall: PolicyTime(microseconds: reading))
    }

    private func stage(at moment: Date) -> DemoReviewStage {
        stages.last { $0.time <= moment }?.event ?? empty
    }
}
