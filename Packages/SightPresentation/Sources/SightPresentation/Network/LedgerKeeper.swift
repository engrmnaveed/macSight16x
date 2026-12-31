// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Keeps the day's ledger for the destinations list and words its rows, off the main actor (views.md §15.4). How the
/// ledger is told each input once, and lets go of a day, is `DayKeeping`'s.
///
/// **Each day is read at the moment it was asked for** (`DestinationLedger.day(at:)`), so that a source that is behind,
/// or has nothing more to say, never leaves a day that reads as a whole one.
///
/// **Words, once per row.** Only the rows that show are worded, and again only when what they say changes
/// (`NetworkCardWords`), which also decides whether the day is shown by place or by program.
///
/// **The pages have an order.** A page is made at a read, and again from the ledger held when "Show all" is chosen,
/// which may be while a read is out. Each has a number, larger than that of every page made before it, and the rows'
/// numbers are given here, one page after another, so no two pages give one number to two places.
///
/// **A day that came without its past connections** (`DayTelling.closed`) has no list, whatever the ledger holds: the
/// page says why. After a read of the store that failed, the ledger goes on with the next one that is answered. Where
/// the store has closed them, the source goes over to a book without them, so nothing of the ledger is left.
///
/// **Which apps have an agent inside** is the session engine's to say, as in the Agents list (`RunningSessions`). It is
/// asked at each read, once the day was told. The page made again from the ledger held has what the last read had.
actor LedgerKeeper: DayKeeping {
    /// Says which of the day's apps have an agent inside now (`RunningSessions.agentsInside(in:)`).
    typealias AsksAgentsInside = @Sendable (DaySessions) async -> AgentsInside

    let source: DaySource
    private let askAgentsInside: AsksAgentsInside?
    private let context: SentenceContext
    private var words = NetworkCardWords()
    private var isOffline = false
    private var recording: RecordingNotice?
    private var pages: UInt64 = 0

    // The day, as `DayKeeping` has it told.
    var day = 0
    var standing: DayStanding?
    private var ledger: DestinationLedger?
    private var sessions: DaySessions?
    private var browsers: Set<SessionID> = []
    private var agentsInside = AgentsInside.none

    /// One page of the day, and what the feed goes by when it publishes it.
    struct Read: Sendable {
        var browsers: Set<SessionID> = []
        let page: NetworkPage
        /// Whether it is the page after "Show all".
        let isOpen: Bool
        /// Where it stands among the pages made: one made later has a larger number.
        let number: UInt64
        /// How many rows were worded for it. For tests and measurement.
        let worded: Int
    }

    init(source: DaySource, agentsInside: AsksAgentsInside? = nil, context: SentenceContext) {
        self.source = source
        askAgentsInside = agentsInside
        self.context = context
    }

    /// The page at a moment, or `nil` when there is none to give: the read was told to stop, its source gave what it
    /// was not asked for, or its day is over. `isOpen` says that "Show all" was chosen, `isOffline` that the Mac was
    /// offline then, `day` which of the feed's days it is asked for, and `moved` is told of each part that came with
    /// more after it.
    func read(
        at moment: Date,
        isOpen: Bool = false,
        isOffline: Bool = false,
        of day: Int = 0,
        recording: RecordingNotice? = nil,
        moved: @Sendable () async -> Void = {}
    ) async -> Read? {
        guard begin(day), var standing = await catchUp(at: moment, moved: moved) else { return nil }
        if let askAgentsInside, let sessions {
            let inside = await askAgentsInside(sessions)
            // While it waited, the read may have been dropped, the day may have begun again, and another read may have
            // told it further, which the page is then of.
            guard !Task.isCancelled, begin(day), let now = self.standing, now.isWhole else { return nil }
            (standing, agentsInside) = (now, inside)
        }
        self.isOffline = isOffline
        self.recording = recording
        return read(of: standing, isOpen: isOpen)
    }

    /// The page made again from the ledger held, asking the source for nothing, or `nil` while none is held, while the
    /// day has been told only in part (the read that is out, or the next one, then gives the page), or once it is over.
    func page(isOpen: Bool, of day: Int = 0) -> Read? {
        guard begin(day), let standing, standing.isWhole else { return nil }
        return read(of: standing, isOpen: isOpen)
    }

    /// Whether nothing of any day is kept: no ledger, no row, no place, no session and no agent in an app. For tests.
    var keepsNothing: Bool {
        standing == nil && ledger == nil && words.isEmpty && sessions == nil && agentsInside == .none
    }

    // MARK: - The ledger

    func open(_ book: LedgerBook) {
        ledger = DestinationLedger(start: book.start)
    }

    func withdraw() {
        if !source.browsers.ids.isSubset(of: browsers) {
            letGo()
        }
    }

    func needsReplay(_: DayTelling) -> Bool {
        guard !source.browsers.ids.isSubset(of: browsers) else { return false }
        // Ended connections are already summed by place. Drop the sums before asking again.
        let all = source.browsers.ids
        letGo()
        browsers = all
        return true
    }

    func apply(_ told: DayTelling) {
        sessions = told.sessions
        browsers.formUnion(source.browsers.ids)
        ledger?.hasUnreadable = told.unreadable > 0
        ledger?.apply(told.hidingPlaces(of: browsers))
    }

    /// Lets go of the ledger, the rows and their places. The rows' numbers go on, so none is given twice.
    func letGo() {
        ledger = nil
        sessions = nil
        browsers = []
        agentsInside = .none
        words.forget()
    }

    // MARK: - The page

    private func read(of standing: DayStanding, isOpen: Bool) -> Read? {
        pages += 1
        if let closed = standing.closed {
            let notice = LedgerNotice(closed, formatter: context.formatter)
            let reason = recording.map { NetworkUnavailable(title: $0.title, detail: $0.detail) }
            let page = NetworkPage.unavailable(reason ?? NetworkUnavailable(notice))
            return Read(page: page, isOpen: isOpen, number: pages, worded: 0)
        }
        guard let day = ledger?.day(at: standing.moment, recordingHeld: recording != nil) else { return nil }
        let made = words.card(of: day, agentsInside: agentsInside, isOpen: isOpen, context: context)
        return Read(
            browsers: browsers, page: NetworkPage(
                day: LedgerSummary(
                    day,
                    source: standing.existence,
                    beganAtErase: standing.position.book.beganAtErase,
                    context: context
                ),
                card: made.card,
                recording: recording,
                fold: made.fold,
                notListed: made.notListed,
                isOffline: isOffline,
                covers: standing.isOwnProcessesOnly ? .yourProcesses : nil
            ),
            isOpen: isOpen,
            number: pages,
            worded: made.worded
        )
    }
}
