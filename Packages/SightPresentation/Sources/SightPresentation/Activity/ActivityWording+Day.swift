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

        /// The gaps of the connection stream.
        private(set) var gaps: [StreamGap] = []

        /// What the sources of its connections cover.
        private(set) var coverage = TimelineCoverage()

        private(set) var browsers = TimelineBrowsers()

        private var watermark: Watermark?

        /// The day as the destinations list keeps it, told of its gaps, its looks and how far its connections were
        /// read, and of no connection: what the page says beside its lines is read from it.
        private var ledger: DestinationLedger

        init(_ book: LedgerBook) {
            start = book.start
            ledger = DestinationLedger(start: book.start)
        }

        mutating func include(_ others: TimelineBrowsers) {
            browsers.include(others)
        }

        mutating func count(_ told: DayTelling, after look: Date? = nil) {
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

    func open(_ book: LedgerBook) {
        let forms = self.book?.start == book.start ? forms : ActivityDayForms()
        letGo()
        self.forms = forms
        self.book = Told(book)
    }

    func apply(_ told: DayTelling) {
        whole.apply(told.hidingPlaces(of: source.browsers.ids))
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
