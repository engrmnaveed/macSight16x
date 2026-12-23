// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The evaluator and the hold queue together, as the filter has them: what the one decides, the other is asked about.
struct KeptStopBench {
    /// What becomes of a flow, the least strict first.
    enum Fate: Int, Comparable {
        /// It goes through, noted or not.
        case goesThrough
        /// It is held, and the person is asked about it.
        case isAskedAbout
        /// It is stopped, by the evaluator or by what the person kept stopped.
        case isStopped

        static func < (one: Fate, other: Fate) -> Bool {
            one.rawValue < other.rawValue
        }
    }

    let evaluator: PolicyEvaluator
    var holds: HoldBench

    init(_ evaluator: PolicyEvaluator, settings: PolicySettings = .standard) {
        self.evaluator = evaluator
        holds = HoldBench(settings: settings)
    }

    /// Holds a flow for its score, whatever the evaluator says of it now, and answers its prompt with Keep stopped.
    @discardableResult
    mutating func keep(
        _ destination: FlowDestination,
        from actor: FlowActor,
        isBrowser: Bool = false
    ) throws -> HoldID {
        let hold = try holds.wait(holds.flow(actor, to: destination, isBrowser: isBrowser))
        #expect(holds.answer(hold, .keepStopped).result == .taken)
        return hold
    }

    /// The decision on a flow whose signals add up to `score`, and what becomes of it.
    mutating func fate(
        of destination: FlowDestination,
        from actor: FlowActor,
        score: Int = 0
    ) -> (fate: Fate, decision: Decision) {
        let key = SignalCase.flow(destination, from: actor)
        let decision = evaluator.decide(
            key, DecisionCase.signals(score: score), at: EvaluationMoment(time: DecisionCase.now)
        )
        return (fate(of: key, decision), decision)
    }

    /// What becomes of a flow the evaluator decided so.
    mutating func fate(of key: FlowKey, _ decision: Decision) -> Fate {
        let flow = holds.flow(
            key.actor, to: key.destination, isOtherAccount: key.isOtherAccount, isBrowser: key.historyIsNotKept,
            reason: decision.reason, rule: decision.rule
        )
        return switch decision.verdict {
        case .stop: .isStopped
        case .hold: holds.isKeptStopped(flow) ? .isStopped : .isAskedAbout
        case .pass, .note: holds.queue.keptStop(letThrough: flow, by: decision) == nil ? .goesThrough : .isStopped
        }
    }
}
