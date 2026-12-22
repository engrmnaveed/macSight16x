// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// What binds a hold: one subject, one account and one target, fixed by its first flow (policy-engine §6, §11).
/// Flows join a hold, and Keep stopped covers a retry, only when all three are equal.
struct HoldKey: Sendable, Hashable {
    /// Who opened the flow, as narrowly as it is known. A program nothing names is told apart by its process and by the
    /// kind of actor it was taken for, and with no process either, each flow is alone: two of them are never taken for
    /// one program.
    enum Subject: Hashable {
        case session(SessionRoot)
        case app(AppSignature)
        case possibleAgent(AppSignature)
        case system
        case process(ProcessKey, Unnamed)
        case flow(ConnectionID)
    }

    /// The kinds of actor that nothing the policy trusts names. One process taken first for one and then for another
    /// has a hold for each, so that a hold has one actor.
    enum Unnamed: Hashable {
        case app, possibleAgent, system, program, notKnown
    }

    /// Who opened the flow.
    let subject: Subject

    /// Whether the program runs as another account on this Mac.
    let isOtherAccount: Bool

    /// Where the flow goes.
    let target: HoldTarget

    /// Reads the key of a held flow.
    init(_ held: HeldFlow) {
        func unnamed(_ kind: Unnamed) -> Subject {
            if case let .known(process) = held.process {
                .process(process, kind)
            } else {
                .flow(held.flow)
            }
        }
        subject = switch held.key.actor {
        case let .session(session): .session(session.root)
        case let .app(signature): signature.map(Subject.app) ?? unnamed(.app)
        case let .possibleAgent(signature): signature.map(Subject.possibleAgent) ?? unnamed(.possibleAgent)
        case .system(.observed): .system
        case .system: unnamed(.system)
        case .program: unnamed(.program)
        case .notKnown: unnamed(.notKnown)
        }
        isOtherAccount = held.isOtherAccount
        target = HoldTarget(held.key.destination, flow: held.flow)
    }

    /// Whether another flow could ever have this key. One that names the flow itself is that flow's alone.
    var canRepeat: Bool {
        if case .flow = subject {
            return false
        }
        if case .notKnown = target.place {
            return false
        }
        return true
    }

    /// Whether two holds share a prompt: the same actor, account and destination. The sessions of one agent share one;
    /// each still has a hold of its own.
    func sharesPrompt(with other: HoldKey) -> Bool {
        guard isOtherAccount == other.isOtherAccount, target == other.target else { return false }
        if case let .session(root) = subject, case let .session(otherRoot) = other.subject {
            return PolicyText.same(root.agent.rawValue, otherRoot.agent.rawValue)
        }
        return subject == other.subject
    }
}
