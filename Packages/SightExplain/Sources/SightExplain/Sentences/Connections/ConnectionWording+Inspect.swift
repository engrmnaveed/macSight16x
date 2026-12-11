// SPDX-License-Identifier: Apache-2.0

extension ConnectionWording {
    /// The one-sentence summary at 16× (B10): a held line as B10 has it, with no lead, "Sight held the connection" and
    /// its answer, and "Nothing was sent." only when nothing was sent at all; any other line as at 1× with the one tool
    /// beside its actor. A name only the program gave follows, as a claim, where the connection has no other name.
    func inspect(_ form: ConnectionForm) -> Sentence {
        var sentence: Sentence = if case let .held(held) = form {
            Sentence(body: heldInspect(held))
        } else {
            glance(form, through: true)
        }
        if let claim = burst.destination.claimSentence(context) {
            sentence = Sentence(lead: sentence.lead, body: sentence.body + " " + claim)
        }
        return sentence
    }

    private func heldInspect(_ held: ConnectionForm.Held) -> String {
        let key: InspectKey = switch held.outcome {
        case .waiting: .heldWaiting
        case .keptStopped: .heldKeptStopped
        case .stoppedAtTimeout: .heldStoppedAtTimeout
        case .allowedOnce: .heldAllowedOnce
        case .allowedForSession: .heldAllowedForSession
        case .addedToScope: .heldAddedToScope
        case .notKnown: .held
        }
        let body = key.text(actor(atStart: true, through: true), heldAmount(held.amount, atLeast: true), destination)
        return held.nothingSent ? body + " " + InspectKey.nothingWasSent.text() : body
    }
}
