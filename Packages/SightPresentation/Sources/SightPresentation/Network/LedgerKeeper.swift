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
/// **Each day is read at the moment it was asked for** (`DestinationLedger.day(at:)`), so that a source that is behind,
/// or has nothing more to say, never leaves a day that reads as a whole one.
///
/// **Words, once per place.** Only the rows that show are worded (`LedgerFold`). A row is worded again only when its
/// place's facts change, or what its words hang on besides them (`ActivityWording.GapWords`): the day, and the Mac's
/// time zone, calendar, locale and clock.
///
/// **The pages have an order.** A page is made at a read, and again from the ledger held when "Show all" is chosen,
/// which may be while a read is out. Each has a number, larger than that of every page made before it, and the rows'
/// numbers are given here, one page after another, so no two pages give one number to two places.
///
/// **The day can begin again** (`begin(_:)`): at an erase and at midnight the feed goes over to another day, and all
/// that was kept of the one before is let go of. Its days are numbered, so that a read or a page asked for before then,
/// whenever its turn comes, neither gives nor leaves anything of the day before.
actor LedgerKeeper {
    private let source: LedgerSource
    private let context: SentenceContext
    private var held: Held?
    private var rows: [LedgerPlace: Worded] = [:]
    private var wordedWith: ActivityWording.GapWords?
    private var identities = NetworkIdentities()
    private var isOffline = false
    private var pages: UInt64 = 0
    /// Which of the feed's days all of this is of.
    private var day = 0

    /// The ledger of a book, as far as it was told.
    private struct Held {
        let ledger: DestinationLedger
        let position: LedgerPosition
        /// The moment of the read that told it last: a page made again later still speaks of that moment.
        let moment: Date
        let coverage: Coverage?
        let isOwnProcessesOnly: Bool
        /// Whether the source had told all it had, or has more of the day to give.
        let isWhole: Bool
    }

    /// A place's row, with the facts it was made from.
    private struct Worded {
        let entry: LedgerEntry
        let row: NetworkRow
    }

    /// One page of the day, and what the feed goes by when it publishes it.
    struct Read: Sendable {
        let page: NetworkPage
        /// Whether it is the page after "Show all".
        let isOpen: Bool
        /// Where it stands among the pages made: one made later has a larger number.
        let number: UInt64
        /// How many rows were worded for it. For tests and measurement.
        let worded: Int
    }

    init(source: LedgerSource, context: SentenceContext) {
        self.source = source
        self.context = context
    }

    /// The page at a moment, or `nil` when there is none to give: the read was told to stop, its source gave what it
    /// was not asked for, or its day is over. `isOpen` says that "Show all" was chosen, `isOffline` that the Mac was
    /// offline then, and `day` which of the feed's days it is asked for.
    func read(at moment: Date, isOpen: Bool = false, isOffline: Bool = false, of day: Int = 0) async -> Read? {
        guard begin(day), let held = await catchUp(at: moment) else { return nil }
        self.isOffline = isOffline
        return read(of: held, isOpen: isOpen)
    }

    /// The page made again from the ledger held, asking the source for nothing, or `nil` while none is held, while the
    /// day has been told only in part (the read that is out, or the next one, then gives the page), or once it is over.
    func page(isOpen: Bool, of day: Int = 0) -> Read? {
        guard begin(day), let held, held.isWhole else { return nil }
        return read(of: held, isOpen: isOpen)
    }

    /// Goes over to one of the feed's days, letting go of the ledger, the rows and their places when it is a later one,
    /// and says whether it is the day kept now: one that is over is not gone back to. The rows' numbers go on, so none
    /// is given twice.
    @discardableResult
    func begin(_ day: Int) -> Bool {
        if day > self.day {
            self.day = day
            held = nil
            rows = [:]
            wordedWith = nil
            identities.keep([])
        }
        return day == self.day
    }

    /// Whether nothing of any day is kept: no ledger, no row and no place. For tests.
    var keepsNothing: Bool {
        held == nil && rows.isEmpty && identities.isEmpty
    }

    // MARK: - The ledger

    /// Asks the source until it has told the day as it stands, and gives the ledger of it, or `nil` when the read was
    /// told to stop, its day ended meanwhile, or the source gave what cannot be gone on from.
    private func catchUp(at moment: Date) async -> Held? {
        let day = day
        while !Task.isCancelled {
            let asked = held?.position
            let given = await source.inputs(asked, moment)
            // While it waited, the read may have been dropped, the day may have begun again, and another read may have
            // gone on from the same position.
            guard !Task.isCancelled, day == self.day, held?.position == asked else { return nil }
            guard given.follows == nil || given.follows == asked else {
                // Nothing can be made of inputs that go on from somewhere else. The day is asked for from its start,
                // once: with nothing held, an answer that goes on from anywhere is refused for good.
                guard asked != nil else { return nil }
                held = nil
                continue
            }
            let now = apply(given, at: moment)
            guard given.hasMore else { return now }
            // A part with more after it that moves nothing on would be asked for for ever.
            guard given.position != asked else { return nil }
        }
        return nil
    }

    /// Applies what the source gave at a moment to the ledger held, or to a new one where it begins a book.
    private func apply(_ given: LedgerInputs, at moment: Date) -> Held {
        var ledger = (given.follows == nil ? nil : held?.ledger)
            ?? DestinationLedger(start: given.position.book.start)
        // Let go of the one held first, so that the ledger is changed in place and not copied.
        held = nil
        ledger.apply(given.inputs)
        let now = Held(
            ledger: ledger, position: given.position, moment: moment, coverage: given.coverage,
            isOwnProcessesOnly: given.isOwnProcessesOnly, isWhole: !given.hasMore
        )
        held = now
        return now
    }

    // MARK: - The page

    private func read(of held: Held, isOpen: Bool) -> Read {
        let day = held.ledger.day(at: held.moment)
        let fold = LedgerFold(day, isOpen: isOpen, context: context)
        let made = rows(fold.shown, of: day)
        pages += 1
        return Read(
            page: NetworkPage(
                day: LedgerSummary(
                    day,
                    source: held.coverage,
                    beganAtErase: held.position.book.beganAtErase,
                    context: context
                ),
                rows: made.rows,
                fold: NetworkFold(fold),
                notListed: day.placesNotListed(context: context).map(\.text),
                isOffline: isOffline,
                covers: held.isOwnProcessesOnly ? .yourProcesses : nil
            ),
            isOpen: isOpen,
            number: pages,
            worded: made.worded
        )
    }

    /// The rows of the places that show, in the list's order, and how many of them were worded now.
    private func rows(_ shown: [LedgerEntry], of day: LedgerDay) -> (rows: [NetworkRow], worded: Int) {
        let words = ActivityWording.GapWords(at: day.start, formatter: context.formatter)
        let kept = words == wordedWith ? rows : [:]
        var made: [LedgerPlace: Worded] = [:]
        var listed: [NetworkRow] = []
        var worded = 0
        for entry in shown {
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
        identities.keep(day.entries.map(\.place))
        return (listed, worded)
    }
}
