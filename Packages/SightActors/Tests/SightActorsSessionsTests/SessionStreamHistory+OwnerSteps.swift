// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions

extension SessionStreamHistory {
    /// What the owner does after an event, in order: a settle while the stream is quiet, a change of registry file, and
    /// a new subscription when the provider's stream ends there.
    enum OwnerStep {
        case settle
        case change(AgentMatcher)
        case subscribeAgain
    }

    /// What the owner does after the event at `index` of `events`, in order.
    func ownerSteps(after index: Int) -> [OwnerStep] {
        var steps: [OwnerStep] = []
        if quietSettles[index] == .beforeTheChange {
            steps.append(.settle)
        }
        if let change = registryChanges[index] {
            steps.append(.change(change))
        }
        if quietSettles[index] == .afterTheChange {
            steps.append(.settle)
        }
        if streamEnds.contains(index) {
            steps.append(.subscribeAgain)
        }
        return steps
    }
}

extension Engine {
    /// Does what the owner does after an event.
    mutating func take(_ steps: [SessionStreamHistory.OwnerStep]) {
        for step in steps {
            switch step {
            case .settle: settle()
            case let .change(recognizer): replaceRecognizer(recognizer)
            case .subscribeAgain: beginOpening(after: SessionStreamHistory.endReason)
            }
        }
    }
}
