// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Keeps the day's ledger for the destinations list and words its rows, off the main actor (views.md §15.4).
///
/// **One ledger, each input once.** A day has far more connections than a minute, and a ledger counts a connection
/// given twice as two. So the ledger is kept from read to read, the source is asked only for what came since, and the
/// ledger and the position it was told up to change together, with nothing in between that waits. Inputs are applied
/// only when they go on from exactly what is held then, or begin a book, which begins a ledger. So a read that was
/// dropped, or passed by another while it waited, leaves nothing half done: whatever it applied before it was dropped
/// stays, and the next read goes on from there.
///
/// **Words, once per place.** A row is worded again only when its place's facts change, or what its words hang on
/// besides them (`ActivityWording.GapWords`): the day, and the Mac's time zone, calendar, locale and clock.
actor LedgerKeeper {
    private let source: LedgerSource
    private let context: SentenceContext
    private var held: Held?
    private var rows: [LedgerPlace: Worded] = [:]
    private var wordedWith: ActivityWording.GapWords?

    /// The ledger of a book, as far as it was told.
    private struct Held {
        let ledger: DestinationLedger
        let position: LedgerPosition
        let coverage: Coverage?
    }

    /// A place's row, with the facts it was made from.
    private struct Worded {
        let entry: LedgerEntry
        let row: NetworkRow
    }

    /// One read: the page, and what the feed keeps of it once it is published.
    struct Read: Sendable {
        /// The rows, or `nil` for a day with none: the card is never drawn empty, and the words for such a day are the
        /// next piece's (F4, N5).
        let page: NetworkPage?
        /// The day in sentences, which the next piece draws over the rows (N5).
        let summary: LedgerSummary?
        /// The number of every place it lists.
        let identities: NetworkIdentities
        /// How many rows were worded for it. For tests and measurement.
        let worded: Int
    }

    init(source: LedgerSource, context: SentenceContext) {
        self.source = source
        self.context = context
    }

    /// The page at a moment, or `nil` when there is none to give: the read was told to stop, or its source gave what
    /// it was not asked for. `identities` are those of the read published last, so that a row on both pages is one row.
    func read(at moment: Date, identities: NetworkIdentities) async -> Read? {
        guard let held = await catchUp(at: moment) else { return nil }
        let day = held.ledger.day
        var identities = identities
        let made = rows(of: day, identities: &identities)
        identities.endRead()
        return Read(
            page: made.rows.isEmpty ? nil : .ledger(NetworkLedger(rows: made.rows)),
            summary: LedgerSummary(
                day,
                source: held.coverage,
                beganAtErase: held.position.book.beganAtErase,
                context: context
            ),
            identities: identities,
            worded: made.worded
        )
    }

    // MARK: - The ledger

    /// Asks the source until it has told the day as it stands, and gives the ledger of it, or `nil` when the read was
    /// told to stop or the source gave what cannot be gone on from.
    private func catchUp(at moment: Date) async -> Held? {
        while !Task.isCancelled {
            let asked = held?.position
            let given = await source.inputs(asked, moment)
            // While it waited, the read may have been dropped, and another may have gone on from the same position.
            guard !Task.isCancelled, held?.position == asked else { return nil }
            guard given.follows == nil || given.follows == asked else {
                // Nothing can be made of inputs that go on from somewhere else. The day is asked for from its start,
                // once: with nothing held, an answer that goes on from anywhere is refused for good.
                guard asked != nil else { return nil }
                held = nil
                continue
            }
            let now = apply(given)
            guard given.hasMore else { return now }
            // A part with more after it that moves nothing on would be asked for for ever.
            guard given.position != asked else { return nil }
        }
        return nil
    }

    /// Applies what the source gave to the ledger held, or to a new one where it begins a book.
    private func apply(_ given: LedgerInputs) -> Held {
        var ledger = (given.follows == nil ? nil : held?.ledger)
            ?? DestinationLedger(start: given.position.book.start)
        // Let go of the one held first, so that the ledger is changed in place and not copied.
        held = nil
        ledger.apply(given.inputs)
        let now = Held(ledger: ledger, position: given.position, coverage: given.coverage)
        held = now
        return now
    }

    // MARK: - The rows

    /// The day's rows in the list's order, and how many of them were worded now. Every place is listed, since nothing
    /// on the page says yet how many a shorter list leaves out (`LedgerFold.footer`, N5).
    private func rows(
        of day: LedgerDay,
        identities: inout NetworkIdentities
    ) -> (rows: [NetworkRow], worded: Int) {
        let words = ActivityWording.GapWords(at: day.start, formatter: context.formatter)
        let kept = words == wordedWith ? rows : [:]
        var made: [LedgerPlace: Worded] = [:]
        var listed: [NetworkRow] = []
        var worded = 0
        for entry in LedgerFold(day, context: context).all {
            let place = entry.place
            let id = identities.identity(of: place)
            if let row = kept[place], row.entry == entry, row.row.id == id {
                made[place] = row
                listed.append(row.row)
                continue
            }
            let row = NetworkRow(DestinationRow(entry, context: context), id: id)
            made[place] = Worded(entry: entry, row: row)
            listed.append(row)
            worded += 1
        }
        rows = made
        wordedWith = words
        return (listed, worded)
    }
}
