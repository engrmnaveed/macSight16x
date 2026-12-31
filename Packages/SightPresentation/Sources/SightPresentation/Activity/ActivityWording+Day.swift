// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// What the timeline keeps of the day it words (views.md §13.14). How it is told each connection once, and lets go of a
/// day, is `DayKeeping`'s.
///
/// **Grouping.** One grouper for each book of the day: each read applies only what came since the last
/// (`BurstGrouper.apply`), and keeps the bursts that closed; the bursts still open come from the grouper each time
/// (`Connections`).
///
/// **Another book** begins with no burst, no gap, no event and no word of the one before, whatever it holds: what was
/// erased must not be brought back by a book that has as many changes. The numbers of its bursts, its events and its
/// shared lines' rows go on from the last book's, so a row that was selected or open is gone and no other is ever taken
/// for it.
extension ActivityWording {
    /// What was told of a book of the day besides its connections, which `Connections` has, and what those tell of the
    /// whole of it.
    struct Told {
        /// When the book's day began.
        let start: Date
        let identity: LedgerBook

        /// The gaps of the connection stream.
        private(set) var gaps: [StreamGap] = []

        /// What the sources of its connections cover.
        private(set) var coverage = TimelineCoverage()

        /// The programs of its connections that Sight knows to be browsers, and the sessions that its source or the Now
        /// page said are treated as one.
        private(set) var browsers: TimelineBrowsers

        private var watermark: Watermark?

        /// The day as the destinations list keeps it, told of its gaps, its looks and how far its connections were
        /// read, and of no connection: what the page says beside its lines is read from it.
        private var ledger: DestinationLedger

        /// Begins a book. `browsers` are those of the book before: its programs are counted from the first again, and
        /// its sessions stay, since no connection of the new one says them, and its source may not either.
        init(_ book: LedgerBook, after browsers: TimelineBrowsers = TimelineBrowsers()) {
            identity = book
            start = book.start
            ledger = DestinationLedger(start: book.start)
            self.browsers = browsers
            self.browsers.beginAgain()
        }

        /// Counts the sessions that the agents' day treats as a browser's, beside those counted before.
        mutating func count(of agents: ActorsLedger) {
            browsers.count(of: agents)
        }

        mutating func include(_ others: TimelineBrowsers) {
            browsers.include(others)
        }

        /// Counts what a telling of the book has: what it gained, the sessions that its source treats as a browser's,
        /// and whether some of what is stored of it could not be read.
        mutating func count(_ told: DayTelling, after look: Date? = nil) {
            browsers.count(of: told.sessions)
            var ofTheDay: [BurstGrouper.Input] = []
            for input in told.inputs.inputs {
                switch input {
                case let .connection(connection):
                    coverage.count(connection)
                    browsers.count(connection)
                    continue
                case let .gap(gap):
                    if let look, gap.to <= look {
                        continue
                    }
                    if gap.stream == .connections {
                        gaps.append(gap)
                    }
                case let .lookedOnly(stretch):
                    guard look == nil else { continue }
                    // The grouper passes over it, and a stretch seen at looks is no gap: the timeline has no line for
                    // it.
                    coverage.count(stretch)
                case let .watermark(mark):
                    watermark = mark
                }
                if look == nil {
                    ofTheDay.append(input)
                }
            }
            // Only the whole day makes the summary, including the history of looks.
            guard look == nil else { return }
            ledger.hasUnreadable = told.unreadable > 0
            ledger.apply(ofTheDay)
        }

        /// What a read of the book is worded with at a depth: how far the streams were read, by the last word of it or
        /// at a moment that nothing says, and the verb that its sources allow.
        func words(at moment: Date, depth: Depth) -> Words {
            Words(
                watermark: watermark ?? Watermark(
                    connections: .unknown(.notReported), processes: .unknown(.notReported), now: moment
                ),
                depth: depth,
                verb: coverage.verb
            )
        }

        /// What the page says of the book beside its lines.
        func summary(
            _ standing: DayStanding, bursts: [Burst], depth: Depth, context: SentenceContext
        ) -> TimelineSummary {
            TimelineSummary(
                ledger.day(at: standing.moment),
                coverage: coverage,
                bursts: bursts,
                depth: depth,
                source: standing.existence,
                beganAtErase: standing.position.book.beganAtErase,
                context: context
            )
        }
    }

    /// Begins a book with nothing of the one before. A day that the store begins again, as when a browser is named,
    /// keeps its form, which does not change under the person's eyes (`ActivityDayForms`); one that began at another
    /// time, as at an erase, is another day. The sessions treated as a browser's stay known too: where the source does
    /// not say them only the Now page does, and it may not be read again for a while.
    func open(_ book: LedgerBook) {
        let forms = self.book?.start == book.start ? forms : ActivityDayForms()
        let next = Told(book, after: self.book?.browsers ?? TimelineBrowsers())
        if whole.replay, self.book?.identity == book {
            // The same day regrouped under a new key does not supersede a pending Now read.
            whole.letGo()
        } else {
            letGo()
        }
        self.forms = forms
        self.book = next
    }

    func withdraw() async {
        let ids = source.browsers.ids
        hide(ids)
        await sinceLook?.withdraw(ids)
    }

    private func hide(_ ids: Set<SessionID>) {
        guard let book, !ids.isSubset(of: book.browsers.sessions) else { return }
        whole.hide(ids)
        self.book?.include(TimelineBrowsers(sessions: ids))
        hourPrograms = [:]
    }

    func needsReplay(_: DayTelling) -> Bool {
        whole.replay
    }

    func apply(_ told: DayTelling) {
        let ids = source.browsers.ids
        hide(ids)
        whole.apply(told.hidingPlaces(of: ids))
        book?.count(told)
    }

    /// Lets go of the bursts, the gaps, the events and all that was worded of them, and of what came since the person
    /// looked. The numbers go on, so none is given twice.
    func letGo() {
        whole.letGo()
        if let old = sinceLook {
            retiring = Task { await old.revoke() }
            sinceLook = nil
        }
        allowance = nil
        book = nil
        gapLines = [:]
        gapWords = nil
        eventIdentities = [:]
        eventRows = [:]
        hourPrograms = [:]
        forms = ActivityDayForms()
    }

    /// Whether nothing of any day is kept: no burst, no gap, no event and no word. For tests.
    var keepsNothing: Bool {
        standing == nil && whole.isEmpty && sinceLook == nil && book == nil && gapLines.isEmpty
            && eventIdentities.isEmpty && eventRows.isEmpty && hourPrograms.isEmpty && forms == ActivityDayForms()
    }
}
