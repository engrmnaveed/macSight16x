// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain

/// The connections of a day first seen after the person last looked at the Now page, grouped and worded by themselves
/// (views.md §16.5).
///
/// **It is told the day by a source of its own.** A page is told each connection once and keeps none, only what it was
/// grouped into, so what came after a look cannot be taken out of the day that Activity has. This is told the day from
/// its start, takes what came after the look, and is told only what is new from then on (`DayKeeping`). The verb, the
/// browsers and the stretches in which Sight could not see are the whole day's, as it was told of it.
///
/// There is one for each look. What it was told stays when a read is dropped, so that the next one goes on from there,
/// and goes with the page (`ActivityWording.letGoOfNewer()`).
actor ActivitySinceLook: DayKeeping {
    let source: DaySource
    /// When the person last looked.
    let look: Date
    private let context: SentenceContext

    var day = 0
    var standing: DayStanding?
    private var newer: ActivityWording.Connections
    private var book: ActivityWording.Told?

    init(_ look: Date, source: DaySource, context: SentenceContext) {
        self.look = look
        self.source = source
        self.context = context
        newer = ActivityWording.Connections(firstSeenAfter: look, context: context)
    }

    /// The lines at 1× at a moment, each worded once, with no place of `browsers` nor of those that the day itself
    /// tells of.
    func answer(
        at moment: Date, without browsers: TimelineBrowsers
    ) async -> Result<(ActivityWording.Worded, TimelineBrowsers), DayNotTold> {
        do throws(DayNotTold) {
            _ = try await stand(at: moment, context.formatter)
            return try .success(word(at: moment, without: browsers))
        } catch {
            return .failure(error)
        }
    }

    func word(
        at moment: Date, without browsers: TimelineBrowsers
    ) throws(DayNotTold) -> (ActivityWording.Worded, TimelineBrowsers) {
        guard let book else { throw DayNotTold(notice: .notRead) }
        let worded = newer.word(
            browsers.withoutPlaces(book.browsers.withoutPlaces(newer.bursts)),
            gaps: book.gaps,
            with: book.words(at: moment, depth: .glance)
        )
        return (worded, book.browsers)
    }

    func open(_ book: LedgerBook) {
        letGo()
        self.book = ActivityWording.Told(book)
    }

    func apply(_ told: DayTelling) {
        newer.apply(told.inputs.inputs)
        book?.count(told)
    }

    func letGo() {
        newer.letGo()
        book = nil
    }
}
