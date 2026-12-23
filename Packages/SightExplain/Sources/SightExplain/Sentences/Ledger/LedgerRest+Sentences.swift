// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension LedgerDay {
    /// What the list says of the places past the most a day lists (`LedgerDay.rest`), under its last row, or nothing
    /// when every place is listed: how many there are, and how many of the person's connections to them were stopped,
    /// are held, were held with no answer known, or were noted. So a line speaks of each place whose row would have
    /// been worth a look. A first contact nothing noted is not one, and the count of those noted as first contacts
    /// says no more than that.
    ///
    /// Another account's are counted in a line of their own and nothing more is said of them (`../decisions.md` #62 a).
    func placesNotListed(context: SentenceContext) -> [Sentence] {
        let formatter = context.formatter
        return rest.flatMap { rest -> [String] in
            guard rest.account == .person else {
                return [
                    Self.line(rest.places, one: .anotherAccountsPlace, other: .anotherAccountsPlaces, formatter),
                ].compactMap(\.self)
            }
            // The counts of what was found are of the same connections, so they are the least there may have been
            // wherever the count of connections is.
            let found = { LedgerCounted($0, isExact: rest.connections.isExact) }
            let decisions = rest.decisions
            let unanswered = found(decisions.heldAnswerNotKnown)
            // Where each one noted was noted as a first contact, one line says both.
            let noted = found(decisions.noted > rest.noted ? decisions.noted : 0)
            return [
                Self.line(rest.places, one: .morePlace, other: .morePlaces, formatter),
                Self.line(found(decisions.stopped), one: .oneStopped, other: .someStopped, formatter),
                Self.line(found(decisions.held), one: .oneHeld, other: .someHeld, formatter),
                Self.line(unanswered, one: .oneHeldAnswerNotKnown, other: .someHeldAnswerNotKnown, formatter),
                Self.line(noted, one: .oneNoted, other: .someNoted, formatter),
                Self.line(found(rest.noted), one: .oneFirstContact, other: .someFirstContacts, formatter),
            ].compactMap(\.self)
        }.map { Sentence(body: $0) }
    }

    /// The line of a count, or `nil` for none.
    private static func line(
        _ counted: LedgerCounted,
        one: LedgerRestKey,
        other: LedgerRestKey,
        _ formatter: SightFormatter
    ) -> String? {
        guard counted.number > 0 else { return nil }
        let count = formatter.count(counted.number)
        return Plural.key(for: counted.number, one: one, other: other)
            .text(counted.isExact ? count : ConnectionPhrase.atLeast.text(count))
    }
}
