// SPDX-License-Identifier: Apache-2.0

import SightPolicy

extension ConnectionWording {
    /// The sentence at 1×, or, with `through`, the sentence at 16× of any line but a held one: the actor carries
    /// its one tool ("Claude Code, through npm,") in place of the helper form.
    func glance(_ form: ConnectionForm, through: Bool) -> Sentence {
        let parts = glanceParts(form, through: through)
        return Sentence(lead: parts.lead, body: parts.body)
    }

    /// The lead and the body of `glance(_:through:)`, its names still marked (`NameMarker`), for a sentence that
    /// adds to it.
    func glanceParts(_ form: ConnectionForm, through: Bool) -> (lead: String?, body: String) {
        let body = switch form {
        case let .flowing(flowing): flowingBody(flowing, through: through)
        case let .held(held): heldBody(held)
        case let .stopped(reason): stoppedBody(reason, through: through)
        }
        return (Self.lead(form), body)
    }

    private func flowingBody(_ flowing: ConnectionForm.Flowing, through: Bool) -> String {
        let actor = actor(atStart: true, through: through)
        if let body = notKeptBody(flowing, actor: actor) {
            return body
        }
        switch flowing {
        case .new:
            return contact(isNew: true, through: through)
        case .talking:
            return SentenceKey.isTalkingTo.text(actor, destination)
        case let .lastSeen(when):
            return FlowingKey.lastSeenTalkingTo.text(actor, destination, when)
        case .downloaded, .sent, .received, .sentAndReceived:
            // 1× says an amount only when exact, as of a hold (`heldAmount(_:atLeast:)`).
            guard through || !burst.countsAreLeast else { return contact(isNew: false, through: through) }
            return amountBody(flowing, actor: actor)
        case .nothing:
            let key: any WordsKey = isNeutral ? NeutralKey.hadNothingSentOrReceived : FlowingKey.madeConnections
            return key.text(actor, count.phrase, destination)
        case .talked:
            return contact(isNew: false, through: through)
        }
    }

    /// A line with an amount: "Claude Code sent 2.1 MB to GitHub.", or in the neutral family "OpenClaw talked to
    /// 192.168.1.20 and sent 2.1 MB.".
    private func amountBody(_ flowing: ConnectionForm.Flowing, actor: String) -> String {
        switch (flowing, isNeutral) {
        case let (.downloaded(size), false):
            FlowingKey.downloadedFrom.text(actor, size, destination)
        case let (.sent(size), false):
            FlowingKey.sentTo.text(actor, size, destination)
        case let (.received(size), false):
            FlowingKey.receivedFrom.text(actor, size, destination)
        case let (.sentAndReceived(sent, received), false):
            FlowingKey.sentToAndReceived.text(actor, sent, destination, received)
        case let (.sent(size), true):
            NeutralKey.talkedToAndSent.text(actor, destination, size)
        case let (.sentAndReceived(sent, received), true):
            NeutralKey.talkedToSentAndReceived.text(actor, destination, sent, received)
        case let (.downloaded(size), true), let (.received(size), true):
            NeutralKey.talkedToAndReceived.text(actor, destination, size)
        case (.new, _), (.talking, _), (.lastSeen, _), (.nothing, _), (.talked, _):
            FlowingKey.talkedTo.text(actor, destination)
        }
    }

    /// A first contact, or a contact with no amount: in the helper form at 1× when one tool an agent ran made every
    /// connection, else with the actor alone ("contacted … for the first time", "talked to"). In the neutral family a
    /// first contact "talked to … for the first time". Another account's agent is never put in the helper form, which
    /// has no place to say whose it is.
    private func contact(isNew: Bool, through: Bool) -> String {
        if !through, !isAnotherAccounts, let tool = helperTool {
            let helper = Subject.bracketedToolPhrase(tool, context: context)
            let key: any WordsKey = switch (isNew, isNeutral) {
            case (true, false): FlowingKey.toolContactedForTheFirstTime
            case (false, false): FlowingKey.toolContacted
            case (true, true): NeutralKey.toolTalkedToForTheFirstTime
            case (false, true): NeutralKey.toolTalkedTo
            }
            // The subject is named as the agent whose tool it was: the sentence does not say it did something.
            return key.text(actor(atStart: false, slot: .agent), helper, destination)
        }
        if isNew {
            let key: any WordsKey = isNeutral ? NeutralKey.talkedToForTheFirstTime : FlowingKey.contactedForTheFirstTime
            return key.text(actor(atStart: false, through: through), destination)
        }
        return FlowingKey.talkedTo.text(actor(atStart: true, through: through), destination)
    }

    /// A held line at 1×: who tried to send how much where, and how the hold stands. The size only when exact.
    private func heldBody(_ held: ConnectionForm.Held) -> String {
        let first = heldFirst(held, atStart: false, through: false, atLeast: false)
        guard let answer = answer(held.outcome) else { return first }
        return first + " " + answer
    }

    /// How a hold stands, as the second sentence at 1×, or `nil` when its answer is not known.
    private func answer(_ outcome: ConnectionForm.Outcome) -> String? {
        let number = answerNumber
        return switch outcome {
        case .waiting: AnswerKey.waiting.text()
        case .keptStopped: Plural.key(for: number, one: AnswerKey.keptStopped, other: .keptStoppedPlural).text()
        case .stoppedAtTimeout:
            Plural.key(for: number, one: AnswerKey.stoppedAtTimeout, other: .stoppedAtTimeoutPlural).text()
        case .allowedOnce: Plural.key(for: number, one: AnswerKey.allowedOnce, other: .allowedOncePlural).text()
        case .allowedForSession:
            Plural.key(for: number, one: AnswerKey.allowedForSession, other: .allowedForSessionPlural).text()
        case .addedToScope:
            notKeptAddedToScope ?? scopeOwner.map { AnswerKey.addedToScope.text($0) }
                ?? AnswerKey.addedToItsScope.text()
        case .notKnown: nil
        }
    }

    /// A stopped line: who tried to reach where, or in the neutral family who had a connection with where, and, when
    /// its scope stopped it in Lockdown, that it is outside its scope (copy guide §3, Stopped). The words for every
    /// other reason are M3-06's.
    private func stoppedBody(_ reason: ReasonCode?, through: Bool) -> String {
        let actor = actor(atStart: false, through: through)
        if let body = notKeptStopped(reason, actor: actor) {
            return body
        }
        let first = isNeutral ? NeutralKey.had.text(actor, count.phrase, destination)
            : HeldKey.triedToReach.text(actor, destination)
        return reason == .lockdown ? first + " " + AnswerKey.outsideScope.text() : first
    }
}
