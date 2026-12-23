// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension LedgerDay {
    /// What the list says of the places past the most a day lists (`LedgerDay.rest`), under its last row, or nothing
    /// when every place is listed: how many there are, and how many of the person's connections to them were stopped,
    /// are held or were first contacts, so that none is hidden without a word.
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
            return [
                Self.line(rest.places, one: .morePlace, other: .morePlaces, formatter),
                Self.line(found(rest.decisions.stopped), one: .oneStopped, other: .someStopped, formatter),
                Self.line(found(rest.decisions.waiting), one: .oneHeld, other: .someHeld, formatter),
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
