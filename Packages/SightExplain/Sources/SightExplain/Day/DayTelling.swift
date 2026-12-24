// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What a source of a day gives when a page asks it (`DaySource`): a book of the day from its start, or what the book
/// has gained since the page asked last, and what the page has to know of the day besides.
public struct DayTelling: Sendable {
    /// The day's connections, gaps and stretches, and how far it was read.
    public let inputs: LedgerInputs

    /// The sessions that were seen to start in the day, all of them each time, in time order. A session that was
    /// already running when Sight first saw it is not among them, and a source that only looks never sees one start.
    public let begun: [SessionStart]

    /// What the day's sources can know.
    public let coverage: DayCoverage

    /// Why the inputs hold no past connections, or no more of them, or `nil` when they hold them all.
    public let closed: PastClosed?

    /// How many connections, runs and gaps of the day are not among the inputs because they could not be read, as when
    /// a later version wrote them. While it is not zero, every total of the day is the least there may have been, so a
    /// page has to read it before it gives one as exact. It may itself be too high, since a connection that could not
    /// be read and has changed since is counted twice: a page can say that some are missing, and not how many.
    public let unreadable: Int

    /// What the store has of the day's sessions (`sessionsGoingOn(in:)`, `browserSessions`), or `nil` where nothing was
    /// read.
    var stored: StoredSessions?

    /// Makes a telling.
    public init(
        inputs: LedgerInputs,
        begun: [SessionStart],
        coverage: DayCoverage,
        closed: PastClosed? = nil,
        unreadable: Int = 0
    ) {
        self.inputs = inputs
        self.begun = begun
        self.coverage = coverage
        self.closed = closed
        self.unreadable = unreadable
    }

    /// The day of a book of which nothing was read at a moment, going on from a position in it if there is one.
    init(
        nothingReadOf book: LedgerBook,
        after position: LedgerPosition? = nil,
        at moment: Date,
        because closed: PastClosed,
        _ coverage: DayCoverage
    ) {
        let unread = Watermark(connections: .unknown(.notReported), processes: .unknown(.notReported), now: moment)
        self.init(
            inputs: LedgerInputs(
                of: book, after: position, mark: position?.mark ?? 1, inputs: [.watermark(unread)], coverage
            ),
            begun: [],
            coverage: coverage,
            closed: closed
        )
    }
}

extension DayTelling: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<day telling>"
}

extension LedgerInputs {
    /// What a book has gained since a position in it, or with none the book from its start, by what its sources can
    /// know.
    init(
        of book: LedgerBook,
        after position: LedgerPosition?,
        mark: UInt64,
        inputs: [BurstGrouper.Input],
        _ coverage: DayCoverage,
        hasMore: Bool = false
    ) {
        let existence = coverage.weakest?.existence
        let isOwnProcessesOnly = coverage.isOwnProcessesOnly
        if let position {
            self.init(
                after: position, mark: mark, inputs: inputs, coverage: existence, hasMore: hasMore,
                isOwnProcessesOnly: isOwnProcessesOnly
            )
        } else {
            self.init(
                book: book, mark: mark, inputs: inputs, coverage: existence, hasMore: hasMore,
                isOwnProcessesOnly: isOwnProcessesOnly
            )
        }
    }
}
