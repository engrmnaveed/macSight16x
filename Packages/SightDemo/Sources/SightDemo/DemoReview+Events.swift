// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightExplain
import SightNet
import SightPolicy

/// What the sample day's queues are given, made from the sample tables.
extension DemoReview {
    /// The index the earlier stops take their identifiers from: past every connection of the day's and of another
    /// account's, so no identifier is shared (`DemoIdentifier`).
    private static let earlierIdentifierBase = 200_000

    /// The day's connections that were noted or held, as they started, and the answer to the hold as it ended.
    static func events(
        _ scenario: DemoScenario,
        _ activity: DemoActivity,
        sessions: [SessionID: FlowSession]
    ) throws(DemoPolicyRefusal) -> [Timed<DemoReviewStage.Event>] {
        let observed = Dictionary(scenario.connections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var events: [Timed<DemoReviewStage.Event>] = []
        var seen: Set<ConnectionID> = []
        for case let .connection(record) in activity.inputs(through: scenario.now) {
            guard let origin = scenario.connectionOrigins[record.id], origin.policy != .passed else { continue }
            let hold = HoldID(rawValue: DemoIdentifier.uuid(.hold, origin.index))
            let item = ReviewItemID(rawValue: DemoIdentifier.uuid(.reviewItem, origin.index))
            if seen.insert(record.id).inserted {
                guard let connection = observed[record.id], let place = DemoPlace(record),
                      let session = record.subject.session.flatMap({ sessions[$0] })
                else {
                    throw .incompleteRecord
                }
                let decided = origin.policy.decision(hasScope: true)
                let flow = HeldFlow(
                    flow: record.id,
                    key: .sample(session, place.flow, connection.transport),
                    process: connection.process,
                    reason: decided.reason,
                    amount: origin.policy.heldAmount,
                    paused: moment(record.firstSeen)
                )
                events.append(Timed(
                    time: record.firstSeen,
                    event: decided.verdict == .hold ? .held(flow, hold) : .decided(flow, decided.verdict, item)
                ))
            }
            if let end = record.end, !origin.policy.letsThrough {
                events.append(Timed(time: end.time, event: .keptStopped(hold, item)))
            }
        }
        return events
    }

    /// The connections that were stopped before the day (`SampleTables.earlierStops`), each by the session its agent
    /// had then, which has ended. The scope it ran under is one of the day's, which stops what is new, and that is why
    /// each was stopped.
    static func earlierStops(
        _ scenario: DemoScenario,
        _ attribution: DemoAttribution,
        _ policy: DemoPolicy
    ) throws(DemoPolicyRefusal) -> [Timed<DemoReviewStage.Event>] {
        var events: [Timed<DemoReviewStage.Event>] = []
        for (index, row) in scenario.tables.earlierStops.enumerated() {
            guard let facts = attribution.facts(startedAs: row.scopeOf),
                  let scope = facts.session.flatMap({ policy.scope(of: $0) }), scope.onNew == .stop
            else {
                throw .incompleteRecord
            }
            let start = moment(scenario.dayStart.addingTimeInterval(TimeInterval(row.sessionStart)))
            let time = scenario.dayStart.addingTimeInterval(TimeInterval(row.time))
            let root = ProcessKey(pid: row.pid, startMicroseconds: start.steady)
            let destination = FlowDestination(names: [], remote: .known(row.remote), direction: .known(.outbound))
            let flow = try HeldFlow(
                flow: ConnectionID(rawValue: DemoIdentifier.uuid(.connection, earlierIdentifierBase + index)),
                key: .sample(session(of: facts, from: root, scope: scope), destination, .tcp),
                process: .known(root),
                reason: .onNewFloor,
                amount: .atStart,
                paused: moment(time)
            )
            let item = ReviewItemID(rawValue: DemoIdentifier.uuid(.reviewItem, earlierIdentifierBase + index))
            events.append(Timed(time: time, event: .decided(flow, .stop, item)))
        }
        return events
    }

    /// The session of a sample agent or bot that runs from a process, in the project its scope is for. Where no rule
    /// of the registry recognized it, it has the weaker kind.
    static func session(
        of facts: DemoAttribution.Facts,
        from root: ProcessKey,
        scope: Scope
    ) throws(DemoPolicyRefusal) -> FlowSession {
        guard let agent = scope.owner.agent else { throw .incompleteRecord }
        do {
            return try FlowSession(
                root: SessionRoot(process: root, agent: agent, rule: facts.rule ?? .executablePath),
                kind: facts.kind == .bot ? .bot : .agent,
                chain: .none,
                project: scope.project.map { .known($0) } ?? .unknown(.notReported)
            )
        } catch {
            throw .model(error)
        }
    }
}

private extension FlowKey {
    /// A sample agent's flow. An agent is no browser, so its history is kept, and the session is the person's own,
    /// not another account's.
    static func sample(_ session: FlowSession, _ destination: FlowDestination, _ transport: Transport) -> FlowKey {
        FlowKey(
            actor: .session(session),
            destination: destination,
            transport: transport,
            historyIsNotKept: false,
            isOtherAccount: false
        )
    }
}

private extension HeldFlow {
    /// A sample flow, as the filter gives one: the person's own, no browser's, and decided by no rule.
    init(
        flow: ConnectionID,
        key: FlowKey,
        process: Observed<ProcessKey>,
        reason: ReasonCode,
        amount: HoldAmount,
        paused: HoldMoment
    ) {
        self.init(
            flow: flow,
            key: key,
            process: process,
            isOtherAccount: false,
            isBrowser: false,
            reason: reason,
            rule: nil,
            amount: amount,
            paused: paused
        )
    }
}

private extension SamplePolicy {
    /// What is known of a flow's bytes as it was decided. The held one says how much it tried to send, as the copy
    /// guide's hold does, though it was held as it started (`docs/engineering/architecture.md` §15.1 (b)).
    var heldAmount: HoldAmount {
        switch self {
        case .passed, .notedAsNew, .shownOnly: .atStart
        case let .heldThenKeptStopped(attempted): .midFlow(alreadySent: 0, attempted: .known(attempted))
        }
    }
}
