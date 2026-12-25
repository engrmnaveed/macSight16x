// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What a source of the day's connections gives when it is asked: a book from its start, or what the book it was asked
/// about has gained since.
///
/// It is what demo mode's sample day gives (`DemoDayTelling`) and what the store's gives (`StoredDays`), each in an
/// answer that says what a page has to know of the day besides (`DayTelling`). It is not `Codable`.
///
/// **What the source keeps to**, since nothing after it can put it right:
///
/// - **Each change once.** A connection given twice after its end is counted twice. So a source goes on from exactly
///   the position it was asked about, or gives a book from its start.
/// - **The order.** A connection's records come in the order of their moments, and none after the one that ends it.
/// - **Until when a connection was known to be open**, where its end was not seen. Its `lastSeen` says so, and nothing
///   else does: the end is only when it was found gone. A source that looks gives the last look that saw it. One that
///   is told of each connection as it happens hears nothing of one that only stays open, so its last word on it can be
///   hours old: of such a connection, ended inside a gap, `lastSeen` is the gap's start, since its end would have been
///   told until then, or the connection's last record if that is later. A record last seen before its first sighting
///   is refused (`ConnectionActivity`), so the gap's start alone would lose a connection first seen inside the gap.
/// - **The whole day.** Where nothing was watched, the inputs say so: every gap in the connection stream, and every
///   stretch in which connections were learned of only at looks (`LookedOnly`). The time before the first run still
///   known is such a gap, after an erase too (`ObservationGap.beforeFirstRun`).
/// - **How far the connections were read**, each time it is asked and with nothing new to tell too: the watermark that
///   ends the inputs says so, and never says more than was read. A day read less far than the moment it is asked for,
///   by more than two minutes, is not said as a whole one (`LedgerCoverage.isBehind`), and one that never says how far
///   is never whole.
/// - **"New" is by the place.** Whether a connection was an actor's first contact is worked out for the place the
///   ledger lists (`LedgerPlace`), and not for its address: a service, or a host, that the actor has reached before is
///   not new at another of its addresses. The first of an actor's connections to a place is the one that says so, and
///   none after it does. A place's row reads "New today" when any of its connections says so.
public struct LedgerInputs: Sendable {
    /// The position the inputs go on from, or `nil` when they are their book's from its start.
    public let follows: LedgerPosition?

    /// How far the book has been told with them.
    public let position: LedgerPosition

    /// The day's connections, as the timeline's own inputs (`BurstGrouper.Input`), ending with a watermark.
    public let inputs: [BurstGrouper.Input]

    /// How the source learns that a connection was made, which a day with none cannot say itself, or `nil` when it has
    /// nothing that would tell it (`LedgerSummary`).
    public let coverage: Coverage?

    /// Whether the book goes on past `position` and was cut there, so that a heavy day is given in parts. The source is
    /// asked again at once, and nothing is shown until it has given them all. A part that has more after it moves the
    /// mark on.
    public let hasMore: Bool

    /// Whether the source sees the connections of the person's own processes and of no others, which none of them can
    /// say. The page that lists them says so. It has no default: a source that left it out would have the page say
    /// nothing of whose connections are missing.
    public let isOwnProcessesOnly: Bool

    /// A book from its start, told up to `mark`.
    public init(
        book: LedgerBook,
        mark: UInt64,
        inputs: [BurstGrouper.Input],
        coverage: Coverage?,
        hasMore: Bool = false,
        isOwnProcessesOnly: Bool
    ) {
        follows = nil
        position = LedgerPosition(book: book, mark: mark)
        self.inputs = inputs
        self.coverage = coverage
        self.hasMore = hasMore
        self.isOwnProcessesOnly = isOwnProcessesOnly
    }

    /// What a book has gained since a position in it, told up to `mark`.
    public init(
        after position: LedgerPosition,
        mark: UInt64,
        inputs: [BurstGrouper.Input],
        coverage: Coverage?,
        hasMore: Bool = false,
        isOwnProcessesOnly: Bool
    ) {
        follows = position
        self.position = LedgerPosition(book: position.book, mark: mark)
        self.inputs = inputs
        self.coverage = coverage
        self.hasMore = hasMore
        self.isOwnProcessesOnly = isOwnProcessesOnly
    }
}

extension LedgerInputs: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<ledger inputs>"
}
