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
    private let budget: LookBudget
    private let parts: LookParts
    private var beforeWords = 0
    private(set) var answering = false

    var day = 0
    var standing: DayStanding?
    private var newer: ActivityWording.Connections
    private var book: ActivityWording.Told?

    init(_ look: Date, source: DaySource, context: SentenceContext, budget: LookBudget, owner: ActivityWording) {
        let parts = LookParts { [stored = source.stored] in await stored?.forget(positionsOf: $0) }
        self.parts = parts
        self.look = look
        self.budget = budget
        self.source = source.limited(by: budget, after: look, parts: parts)
        self.context = context
        newer = ActivityWording.Connections(firstSeenAfter: look, context: context)
        budget.register(parts) { [weak self, weak owner] in
            guard let self else { return }
            await revoke()
            await owner?.discard(self)
        }
    }

    deinit {
        Task { [parts, budget] in await parts.end(budget: budget) }
    }

    /// The lines at 1× at a moment, each worded once, with no place of `browsers` nor of those that the day itself
    /// tells of.
    func answer(
        at moment: Date, without browsers: TimelineBrowsers
    ) async -> Result<Answer, DayNotTold> {
        answering = true
        defer { answering = false }
        do throws(DayNotTold) {
            _ = try await stand(at: moment, context.formatter)
            return try .success(word(at: moment, without: browsers))
        } catch {
            return .failure(error)
        }
    }

    struct Answer {
        let words: ActivityWording.Worded
        let browsers: TimelineBrowsers
        let edition: BrowserSessions.Edition
    }

    private func word(
        at moment: Date, without browsers: TimelineBrowsers
    ) throws(DayNotTold) -> Answer {
        let edition = source.browsers.edition
        withdraw(edition.ids)
        guard !budget.exhausted, let book else { throw DayNotTold(notice: .notRead) }
        let worded = newer.word(
            browsers.withoutPlaces(book.browsers.withoutPlaces(newer.bursts)),
            gaps: book.gaps,
            with: book.words(at: moment, depth: .glance),
            keep: { [budget, beforeWords, parts] in budget.keep(bytes: beforeWords + $0, for: parts) }
        )
        guard !budget.exhausted else { throw DayNotTold(notice: .notRead) }
        return Answer(words: worded, browsers: book.browsers, edition: edition)
    }

    func open(_ book: LedgerBook) {
        letGo()
        self.book = ActivityWording.Told(book)
    }

    func withdraw(_ ids: Set<SessionID>) {
        if let book, !ids.isSubset(of: book.browsers.sessions) {
            newer.hide(ids)
            self.book?.include(TimelineBrowsers(sessions: ids))
        }
    }

    func needsReplay(_: DayTelling) -> Bool {
        withdraw(source.browsers.ids)
        return newer.replay
    }

    func apply(_ told: DayTelling) {
        let ids = source.browsers.ids
        withdraw(ids)
        newer.apply(told.hidingPlaces(of: ids))
        book?.count(told, after: look)
        let gaps = (book?.gaps.capacity ?? 0) * 256
        let names = (book?.browsers.retainedBytes ?? 0) + told.begun.count * 1024
        beforeWords = newer.groupedBytes + gaps + names
        _ = budget.keep(bytes: beforeWords + newer.cachedBytes, for: parts)
    }

    func revoke() async {
        begin(day + 1)
        await parts.end(budget: budget)
    }

    func letGo() {
        beforeWords = 0
        newer.letGo()
        book = nil
    }
}
