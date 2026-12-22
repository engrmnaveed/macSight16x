// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// Who opened a flow, as narrowly as it is known. A program nothing names is told apart by its process and by the kind
/// of actor it was taken for, and with no process either, each flow is alone: two of them are never taken for one
/// program.
enum HoldSubject: Sendable, Hashable {
    case session(SessionRoot)
    case app(AppSignature)
    case possibleAgent(AppSignature)
    case system
    case process(ProcessKey, Unnamed)
    case flow(ConnectionID)

    /// The kinds of actor that nothing the policy trusts names. One process taken first for one and then for another
    /// has a hold for each, so that a hold has one actor.
    enum Unnamed: Hashable {
        case app, possibleAgent, system, program, notKnown
    }

    /// Reads the subject of an actor and its process, or `nil` if nothing tells it from another.
    init?(_ actor: FlowActor, process: Observed<ProcessKey>) {
        func unnamed(_ kind: Unnamed) -> HoldSubject? {
            guard case let .known(process) = process else { return nil }
            return .process(process, kind)
        }
        let subject: HoldSubject? = switch actor {
        case let .session(session): .session(session.root)
        case let .app(signature): signature.map(HoldSubject.app) ?? unnamed(.app)
        case let .possibleAgent(signature): signature.map(HoldSubject.possibleAgent) ?? unnamed(.possibleAgent)
        case .system(.observed): .system
        case .system: unnamed(.system)
        case .program: unnamed(.program)
        case .notKnown: unnamed(.notKnown)
        }
        guard let subject else { return nil }
        self = subject
    }

    /// Whether another flow could ever have this subject. One that names the flow itself is that flow's alone.
    var canRepeat: Bool {
        if case .flow = self {
            false
        } else {
            true
        }
    }

    /// Whether two subjects are one, or sessions of one agent: what shares a prompt.
    func isSameActor(as other: HoldSubject) -> Bool {
        if case let .session(root) = self, case let .session(otherRoot) = other {
            return PolicyText.same(root.agent.rawValue, otherRoot.agent.rawValue)
        }
        return self == other
    }

    /// Whether the holds of two subjects count towards one limit (`HoldQueue.mostForOneActor`): those of an agent
    /// whatever the session, and those of a signed app whatever it was taken for. Programs that nothing names count
    /// together, since one of them can start as many processes as it likes.
    func countsWith(_ other: HoldSubject) -> Bool {
        switch (self, other) {
        case let (.app(signature), .possibleAgent(otherSignature)),
             let (.possibleAgent(signature), .app(otherSignature)):
            signature == otherSignature
        case (.process, .process), (.process, .flow), (.flow, .process), (.flow, .flow):
            true
        default:
            isSameActor(as: other)
        }
    }
}
