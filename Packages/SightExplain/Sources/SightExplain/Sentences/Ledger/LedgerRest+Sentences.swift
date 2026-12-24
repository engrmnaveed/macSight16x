// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension LedgerDay {
    /// What the list says of the places past the most a day lists (`LedgerDay.rest`), under its last row, or nothing
    /// when every place is listed: how many there are, and how many of the person's connections to them were stopped,
    /// are held, were held with no answer known, or were noted. So a line speaks of each place whose row would have
    /// been worth a look. A first contact nothing noted is not one, and the count of those noted as first contacts
    /// says no more than that.
    ///
    /// On a day of addresses alone this Mac's ports are not among the places counted, as they are not in the day's
    /// sentence (`LedgerSummary`; the lead's ruling R2 on M2-13). Beside a browser the person's places have no line at
    /// all there: nothing says whose they were, and none of a browser's is counted (`../decisions.md` #98). The day's
    /// sentence then says "at least". No policy decides on such a day, whose sources cover no names.
    ///
    /// Another account's are counted in a line of their own and nothing more is said of them (`../decisions.md` #62 a).
    /// A list `byProgram` (`LedgerByProgram`) has no row for any of them, so that line counts them all.
    func placesNotListed(byProgram: Bool = false, context: SentenceContext) -> [Sentence] {
        let formatter = context.formatter
        let mayBeOfBrowser = coverage.hasNoNames && !browsers.isEmpty
        let own = rest.first { $0.account == .person && !mayBeOfBrowser }.map { rest -> [String?] in
            // The counts of what was found are of the same connections, so they are the least there may have been
            // wherever the count of connections is.
            let found = { LedgerCounted($0, isExact: rest.connections.isExact) }
            let decisions = rest.decisions
            let unanswered = found(decisions.heldAnswerNotKnown)
            // Where each one noted was noted as a first contact, one line says both.
            let noted = found(decisions.noted > rest.noted ? decisions.noted : 0)
            let ports = coverage.hasNoNames ? rest.thisMacPorts : 0
            let places = LedgerCounted(rest.places.number - ports, isExact: rest.places.isExact)
            return [
                Self.line(places, one: .morePlace, other: .morePlaces, formatter),
                Self.line(found(decisions.stopped), one: .oneStopped, other: .someStopped, formatter),
                Self.line(found(decisions.held), one: .oneHeld, other: .someHeld, formatter),
                Self.line(unanswered, one: .oneHeldAnswerNotKnown, other: .someHeldAnswerNotKnown, formatter),
                Self.line(noted, one: .oneNoted, other: .someNoted, formatter),
                Self.line(found(rest.noted), one: .oneFirstContact, other: .someFirstContacts, formatter),
            ]
        }
        let another = Self.line(
            anotherAccountsNotListed(byProgram: byProgram),
            one: .anotherAccountsPlace, other: .anotherAccountsPlaces, formatter
        )
        return ((own ?? []) + [another]).compactMap(\.self).map { Sentence(body: $0) }
    }

    /// How many places of another account a list has no row for.
    private func anotherAccountsNotListed(byProgram: Bool) -> LedgerCounted {
        let listed = byProgram ? entries.count { $0.account == .another } : 0
        guard let rest = rest.first(where: { $0.account == .another }) else {
            return LedgerCounted(listed, isExact: !coverage.mayHaveMissed)
        }
        return LedgerCounted(rest.places.number + listed, isExact: rest.places.isExact)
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
