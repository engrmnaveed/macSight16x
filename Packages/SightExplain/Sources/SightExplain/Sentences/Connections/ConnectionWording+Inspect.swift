// SPDX-License-Identifier: Apache-2.0

extension ConnectionWording {
    /// The one-sentence summary at 16× (B10): a held line as B10 has it, with no lead, "Sight held the connection" (or
    /// a count of them) and its answer, and "Nothing was sent." only when nothing was sent at all; any other line as at
    /// 1× with the one tool beside its actor. A name only the program gave follows, as a claim, where the connection
    /// has no other name.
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
        let first = heldFirst(held, atStart: true, through: true, atLeast: true)
        let object = count.heldObject
        let number = count.pluralNumber
        let clause = switch held.outcome {
        case .waiting:
            InspectKey.heldWaiting.text(object)
        case .keptStopped:
            Plural.key(for: number, one: InspectKey.heldKeptStopped, other: .heldKeptStoppedPlural).text(object)
        case .stoppedAtTimeout:
            Plural.key(for: number, one: InspectKey.heldStoppedAtTimeout, other: .heldStoppedAtTimeoutPlural)
                .text(object)
        case .allowedOnce:
            Plural.key(for: number, one: InspectKey.heldAllowedOnce, other: .heldAllowedOncePlural).text(object)
        case .allowedForSession:
            Plural.key(for: number, one: InspectKey.heldAllowedForSession, other: .heldAllowedForSessionPlural)
                .text(object)
        case .addedToScope:
            scopeOwner.map { InspectKey.heldAddedToScope.text(object, $0) } ?? InspectKey.heldAddedToItsScope
                .text(object)
        case .notKnown:
            InspectKey.held.text(object)
        }
        let body = first + " " + clause
        return held.nothingSent ? body + " " + InspectKey.nothingWasSent.text() : body
    }
}
