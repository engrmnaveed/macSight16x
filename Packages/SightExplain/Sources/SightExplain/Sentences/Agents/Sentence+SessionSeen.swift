// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What a session's page (B7) says of how much of the session Sight could see, so that an empty list, a missing name
/// and an old page never read as facts about the agent.
public extension Sentence {
    // MARK: A page that could not be read again

    /// Under the header of a page that stands as it was last read: "Sight couldn't read this session again. This is how
    /// it was at 10:02 AM." A read of another day says which: "yesterday at 11:58 PM".
    static func sessionNotReadAgain(lastRead: Date, now: Date, context: SentenceContext) -> Sentence {
        let when = WhenPhrase.time(lastRead, now: now, formatter: context.formatter)
        return Sentence(body: when.map { SessionSeenKey.notReadAgain.text($0) }
            ?? SessionSeenKey.notReadAgainAlone.text())
    }

    /// The state beside the name on such a page: "Working for 50 min, as of 10:02 AM". The state is the one of the
    /// last read, so it stands alone where the formatter cannot show when that was.
    static func sessionState(
        _ state: Sentence,
        asOf lastRead: Date,
        now: Date,
        context: SentenceContext
    ) -> Sentence {
        let formatter = context.formatter
        let clock = formatter.clockTime(lastRead)
        guard clock != SightFormatter.placeholder else { return state }
        let day = formatter.calendar.isDate(lastRead, inSameDayAs: now)
            ? nil
            : formatter.day(lastRead, now: now, context: .middleOfSentence)
        let when = day.map { WhenPhrase.dayAtTime.text($0, clock) } ?? clock
        return Sentence(body: SessionSeenKey.stateAsOf.text(state.text, when))
    }

    // MARK: What the source cannot see

    /// The line under the page's sentence that says why its figures are the least there may have been: how far the
    /// connections were read, then that Sight only looks from time to time. `nil` where neither is so.
    ///
    /// `source` is how the source of the connections learns that one was made, which a session with no connection
    /// cannot say itself, as for the day's list (`LedgerSummary`).
    static func sessionNotice(_ day: LedgerDay, source: Coverage, context: SentenceContext) -> Sentence? {
        let behind = connectionsBehind(day, context: context)?.text
        let isSampled = day.entries.isEmpty && source == .sampled
        let looking = LedgerNotes.looking(day.coverage, isSampled: isSampled, context.formatter)
        return switch (behind, looking) {
        case let (behind?, looking?): Sentence(body: StatusKey.twoSentences.text(behind, looking))
        case let (line?, nil), let (nil, line?): Sentence(body: line)
        case (nil, nil): nil
        }
    }

    /// In place of the rows of a session with no connection: "No connections yet." where Sight would have seen one,
    /// and otherwise "Sight hasn't seen any connections.", since there may have been some. The ledger counts from the
    /// day's start, so of a session that began before it they speak of today. `nil` where there is a connection.
    static func noConnections(_ day: LedgerDay, source: Coverage) -> Sentence? {
        guard day.entries.isEmpty, day.rest.isEmpty else { return nil }
        let isToday = day.scope.life?.start.isBefore(day.start) ?? false
        let isWhole = source == .exact && !day.coverage.mayHaveMissed
        let key: SessionSeenKey = switch (isWhole, isToday) {
        case (true, false): .noConnections
        case (true, true): .noConnectionsToday
        case (false, false): .noneSeen
        case (false, true): .noneSeenToday
        }
        return Sentence(body: key.text())
    }

    /// In place of the Commands lane where Sight has none to show and cannot say that there were none, since an empty
    /// lane says that nothing ran: "Sight hasn't seen any commands." where its source can miss one, and "Commands
    /// aren't being watched." where no source tells of them. `nil` where the count can be said, zero included.
    static func noCommands(_ summary: SessionSummary) -> Sentence? {
        switch summary.commands.value {
        case .unknown:
            commandsNotWatched
        case .known(0) where summary.commands.coverage != .exact:
            Sentence(body: (summary.period == .today
                    ? SessionSeenKey.noCommandsSeenToday
                    : .noCommandsSeen).text())
        case .known:
            nil
        }
    }

    /// Under the rows, once: "Sight can't see the names of these addresses, or how much data moved." Each half is said
    /// only where no connection of the session has a source that sees it, so that it is true of every row above it.
    /// `nil` where neither is so.
    static func notSeenOfPlaces(_ day: LedgerDay) -> Sentence? {
        let addresses = day.entries.count { SessionGroup($0) == .notNamed }
        let hasNoNames = addresses > 0 && day.coverage.names == [.unavailable]
        // An address past those the ledger lists may be there too.
        let isOne = addresses == 1 && day.rest.isEmpty
        let key: SessionSeenKey? = switch (hasNoNames, day.coverage.bytes == [.unavailable]) {
        case (true, true): isOne ? .nameAndAmountsNotSeen : .namesAndAmountsNotSeen
        case (true, false): isOne ? .nameNotSeen : .namesNotSeen
        case (false, true): .amountsNotSeen
        case (false, false): nil
        }
        return key.map { Sentence(body: $0.text()) }
    }
}
