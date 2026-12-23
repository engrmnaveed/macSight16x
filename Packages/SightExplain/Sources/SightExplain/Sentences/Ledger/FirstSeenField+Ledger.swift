// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension FirstSeenField {
    /// The First seen cell of a place's row (B9): "New today, 9:26 AM", "Seen before", "Not known", or "Not kept" for
    /// the browsers' row and for the other whose places are not kept.
    ///
    /// "New" is an actor's first contact, as in the timeline and in the Status column, so a place one agent has used
    /// for weeks reads "New today" when another reaches it for the first time. Where the actor's answer is not known,
    /// this Mac's own first contact makes it new, since then no program here had reached it. No other date is said:
    /// Sight does not say when it first saw a place on an earlier day.
    ///
    /// Of another account's place nothing is said of a first contact, whatever its connections' records hold: it is
    /// shown for visibility alone (`../decisions.md` #62 a), so it reads "Not known", with no time.
    init(_ entry: LedgerEntry, formatter: SightFormatter) {
        guard let contact = entry.kept?.firstContact else {
            self.init(kind: .notKept, text: RowKey.notKept.text())
            return
        }
        guard entry.account == .person else {
            self.init(kind: .notKnown, text: RowKey.notKnown.text())
            return
        }
        switch (contact.forActor, contact.forMac) {
        case let (.first(time), _), let (.notKnown, .first(time)):
            self.init(kind: .new, text: LedgerKey.newToday.text(formatter.clockTime(time)))
        case (.seenBefore, _), (.notKnown, .seenBefore):
            // A place this Mac is known to have reached before is not new to it, whoever's first contact is not known.
            self.init(kind: .seenBefore, text: RowKey.seenBefore.text())
        case (.notKnown, .notKnown):
            self.init(kind: .notKnown, text: RowKey.notKnown.text())
        }
    }
}
