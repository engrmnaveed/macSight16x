// SPDX-License-Identifier: Apache-2.0

import SightPolicy

extension ConnectionWording {
    /// The sentence at 1×, or, with `through`, the sentence at 16× of any line but a held one: the actor carries
    /// its one tool ("Claude Code, through npm,") in place of the helper form.
    func glance(_ form: ConnectionForm, through: Bool) -> Sentence {
        let lead = Self.lead(form)
        let body = switch form {
        case let .flowing(flowing): flowingBody(flowing, through: through)
        case let .held(held): heldBody(held)
        case let .stopped(reason): stoppedBody(reason, through: through)
        }
        return Sentence(lead: lead, body: body)
    }

    private func flowingBody(_ flowing: ConnectionForm.Flowing, through: Bool) -> String {
        let actor = actor(atStart: true, through: through)
        switch flowing {
        case .new:
            return contact(isNew: true, through: through)
        case .talking:
            return SentenceKey.isTalkingTo.text(actor, destination)
        case let .lastSeen(time):
            return FlowingKey.lastSeenTalkingTo.text(actor, destination, time)
        case let .downloaded(size):
            return FlowingKey.downloadedFrom.text(actor, size, destination)
        case let .sent(size):
            return FlowingKey.sentTo.text(actor, size, destination)
        case let .received(size):
            return FlowingKey.receivedFrom.text(actor, size, destination)
        case let .sentAndReceived(sent, received):
            return FlowingKey.sentToAndReceived.text(actor, sent, destination, received)
        case .nothing:
            return FlowingKey.nothingSentOrReceived.text(actor, destination)
        case .talked:
            return contact(isNew: false, through: through)
        }
    }

    /// A first contact, or a contact with no amount: in the helper form at 1× when one tool an agent ran made every
    /// connection, else with the actor alone ("contacted … for the first time", "talked to").
    private func contact(isNew: Bool, through: Bool) -> String {
        if !through, let tool = helperTool {
            let helper = Subject.toolPhrase(tool, context: context)
            let key: FlowingKey = isNew ? .toolContactedForTheFirstTime : .toolContacted
            return key.text(actor(atStart: false), helper, destination)
        }
        if isNew {
            return FlowingKey.contactedForTheFirstTime.text(actor(atStart: false, through: through), destination)
        }
        return FlowingKey.talkedTo.text(actor(atStart: true, through: through), destination)
    }

    /// A held line at 1×: who tried to send how much where, and how the hold stands. The size only when exact.
    private func heldBody(_ held: ConnectionForm.Held) -> String {
        let key: HeldKey = switch held.outcome {
        case .waiting: .triedToSendWaiting
        case .keptStopped: .triedToSendKeptStopped
        case .stoppedAtTimeout: .triedToSendStoppedAtTimeout
        case .allowedOnce: .triedToSendAllowedOnce
        case .allowedForSession: .triedToSendAllowedForSession
        case .addedToScope: .triedToSendAddedToScope
        case .notKnown: .triedToSend
        }
        return key.text(actor(atStart: false), heldAmount(held.amount, atLeast: false), destination)
    }

    /// A stopped line: who tried to reach where, and, when its scope stopped it in Lockdown, that it is outside its
    /// scope (copy guide §3, Stopped). The words for every other reason are M3-06's.
    private func stoppedBody(_ reason: ReasonCode?, through: Bool) -> String {
        let key: HeldKey = reason == .lockdown ? .triedToReachOutsideScope : .triedToReach
        return key.text(actor(atStart: false, through: through), destination)
    }
}
