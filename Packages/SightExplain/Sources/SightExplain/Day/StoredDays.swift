// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet

/// Tells a page the day that is stored (store.md §15.12), as `LedgerInputs` has it told: a book from its start, and
/// then what the book has gained each time the page asks again.
///
/// **By the Mac's clock.** The day is the one the page's moment is in, and every time of it is told as that clock has
/// it, also where store time is off (`DayClock`).
///
/// **One for each page.** It goes on from where the page stands: the last position it gave, or the one before, for a
/// page that dropped the last answer. Asked from any other, it tells the day from its start.
///
/// **Another book** is begun when the day begins at another moment, at midnight or after an erase; when the Mac's clock
/// and store time have come to differ by something else; when the names have changed (`change(to:)`); and when what was
/// told no longer holds (`DayTeller`). On an ordinary day only the last happens between midnights, and seldom: the row
/// of a connection that was told whole changes, as when who made another one is known late.
///
/// **Past connections closed.** While where a browser connected may still have to be cleared, the store gives none.
/// The day then has a book of its own, with when Sight looked and when not, and says why (`DayTelling.closed`). Each
/// ask tries for the connections first, and the day begins again with them once the store gives them. A store that
/// cannot be read leaves the page what it has, and says so.
public actor StoredDays {
    /// How often an ask begins again before it says that the day could not be read.
    private static let tries = 4

    private let store: any FlowDayReads
    private let sources: [ProviderCapabilities]
    private let dayStart: @Sendable (Date) -> Date
    private let partSize: Int
    private var names: DayNames
    /// How often the names have changed.
    private var renamed = 0
    /// How many books were begun.
    private var editions: UInt64 = 0
    /// How often it was asked. An ask that another has passed stores nothing.
    private var asks = 0
    /// The tellings the page can go on from, the latest last.
    private var kept: [Kept] = []
    private var positions: UUID?
    private var edition: BrowserSessions.Edition?

    /// Makes the source of one page.
    ///
    /// - Parameters:
    ///   - store: Where the day is stored.
    ///   - sources: The sources of connections of this build.
    ///   - names: What gives the actors and the places their names.
    ///   - partSize: The most connections read at a time.
    ///   - dayStart: The midnight a moment's day began at, by the Mac's calendar and time zone as they are now.
    public init(
        store: some FlowDayReads,
        sources: [ProviderCapabilities],
        names: DayNames,
        partSize: Int = 2000,
        dayStart: @escaping @Sendable (Date) -> Date
    ) {
        self.store = store
        self.sources = sources
        self.names = names
        self.partSize = max(partSize, 1)
        self.dayStart = dayStart
    }

    /// Goes over to other names. The day is told again from its start at the next ask, unless they give the same.
    public func change(to names: DayNames) {
        guard !names.givesTheSame(as: self.names) else { return }
        self.names = names
        renamed += 1
        forget()
    }

    /// What the day has gained since a position, as it stood at a moment (`DaySource.tell(from:at:)`).
    ///
    /// It throws `CancellationError` when its task was cancelled or the page has asked again meanwhile, and nothing
    /// else.
    public func tell(
        from position: LedgerPosition?, at moment: Date, positionsOf owner: UUID? = nil
    ) async throws -> DayTelling {
        try Task.checkCancellation()
        if positions != owner {
            kept = []
            positions = owner
        }
        asks += 1
        let number = asks
        for _ in 0 ..< Self.tries {
            let ask = Ask(number: number, moment: moment, midnight: dayStart(moment), names: renamed)
            let from = kept.last {
                $0.position == position && $0.book.midnight == ask.midnight && $0.names == ask.names
            }
            if let telling = try await tell(from: from, ask) {
                return telling
            }
        }
        return nothingRead(at: moment, because: .notReadable)
    }

    /// The room for open connections in each telling the page can go on from, the latest last (`DayTeller.room`).
    var room: [(has: Int, uses: Int)] {
        kept.map(\.teller.room)
    }

    /// The source a page reads, with the state of what gives the store its connections.
    public nonisolated func source(
        browsers: BrowserSessions, positionsOf owner: UUID? = nil, state: @escaping @Sendable () async -> ObserverState
    ) -> DaySource {
        browsers.watch(self) { days, _ in
            Task { await days.discardOldDay() }
        }
        return DaySource(
            browsers: browsers, coverage: DayCoverage(sources),
            tell: { try await self.read(from: $0, at: $1, owner: owner, edition: browsers.edition) },
            state: state, stored: self
        )
    }

    private func read(
        from position: LedgerPosition?, at moment: Date, owner: UUID?, edition: BrowserSessions.Edition
    ) async throws -> DayTelling {
        guard edition.isCurrent else { throw CancellationError() }
        discardOldDay()
        self.edition = edition
        return try await tell(from: position, at: moment, positionsOf: owner)
    }

    func discardOldDay() {
        if edition?.isCurrent == false {
            forget()
        }
    }

    /// Drops the cursors and also revokes any answer still out.
    public func forget(positionsOf owner: UUID? = nil) {
        guard owner == nil || owner == positions else { return }
        edition = nil
        positions = nil
        asks += 1
        kept = []
    }

    /// Conservative storage allowance for both saved positions of the source of Now's lines.
    public var retainedBytes: Int {
        kept.reduce(0) { sum, saved in
            let frame = saved.frame
            let sessions = frame.sessions.sessions.reduce(0) { $0 + Self.bytes(of: $1.session) }
            return sum + saved.teller.retainedBytes + frame.runs.count * 1024 + frame.gaps.count * 256 + sessions
        }
    }

    /// The session row, its root and identifiers, plus the lengths of the names actually held.
    private static func bytes(of session: FlowSession) -> Int {
        let root = session.rootProgram
        let signing = root.signing.value
        let names = [
            session.project.value?.path, session.hostName.value, session.actor.fallbackName?.text,
            root.path.value, signing?.signingIdentifier, signing?.teamIdentifier,
        ]
        return names.reduce(1024) { $0 + ($1?.untrusted.utf8.count ?? 0) }
    }
}

// MARK: - One try

private extension StoredDays {
    /// A telling of the day that the page can go on from.
    struct Kept {
        let book: DayBook
        let mark: UInt64
        /// How far the connections were read, or `nil` for a book without them.
        let read: FlowDayPosition?
        let teller: DayTeller
        /// What else was stored of the day.
        let frame: FlowDayFrame
        /// Which names it was told by.
        let names: Int

        var position: LedgerPosition {
            LedgerPosition(book: book.ledger, mark: mark)
        }
    }

    /// What a try goes by. If the day's start or the names are others once the store has answered, it is void.
    struct Ask {
        let number: Int
        let moment: Date
        let midnight: Date
        let names: Int
    }

    /// Tells the next part of a telling, or the first of a new book, or `nil` when another try is needed: what it went
    /// by has changed meanwhile, or what was told no longer holds.
    func tell(from: Kept?, _ ask: Ask) async throws(CancellationError) -> DayTelling? {
        if let from, let read = from.read {
            switch try await part(of: from.book, after: read, ask) {
            case let .success(part): return take(part, in: from.book, after: from, ask)
            // The day goes on without its connections, in a book of its own.
            case .failure(.clearing):
                kept = []
                return try await tell(from: nil, ask)
            case let .failure(error): return stays(at: from, because: error, ask)
            }
        }
        // Whether the day begins at midnight or at an erase, only the store says, and by how much its time is off. It
        // says both whatever the day it is asked for.
        let book: DayBook
        switch try await frame(since: ask.midnight, ask) {
        case let .success(frame):
            editions += 1
            book = DayBook(midnight: ask.midnight, frame, edition: editions, by: from?.book.clock)
        case let .failure(error): return stays(at: from, because: error, ask)
        }
        switch try await part(of: book, after: nil, ask) {
        case let .success(part): return take(part, in: book, after: nil, ask)
        case let .failure(.clearing(why)):
            kept.removeAll { $0.read != nil }
            return try await tellWithoutConnections(of: book, after: from, because: PastClosed(.clearing(why)), ask)
        case let .failure(error): return stays(at: from, because: error, ask)
        }
    }

    /// Tells the day without its connections: the next of a book that has none, or a new one.
    func tellWithoutConnections(
        of book: DayBook,
        after from: Kept?,
        because closed: PastClosed,
        _ ask: Ask
    ) async throws(CancellationError) -> DayTelling? {
        let from = from.flatMap { $0.read == nil && $0.book.isSameDay(as: book) ? $0 : nil }
        let book = from?.book ?? book
        switch try await frame(since: book.start, ask) {
        case let .success(frame):
            return take(DayTeller.Part(frame: frame, connections: nil), in: book, after: from, because: closed, ask)
        case let .failure(error):
            return stays(at: from, because: error, ask)
        }
    }

    func part(
        of book: DayBook,
        after position: FlowDayPosition?,
        _ ask: Ask
    ) async throws(CancellationError) -> Result<DayTeller.Part, FlowReadError> {
        let given: Result<DayTeller.Part, FlowReadError>
        do throws(FlowReadError) {
            let part = try await store.day(from: book.start, after: position, limit: partSize)
            given = .success(DayTeller.Part(part, after: position))
        } catch {
            given = .failure(error)
        }
        try check(ask)
        return given
    }

    func frame(since start: Date, _ ask: Ask) async throws(CancellationError) -> Result<FlowDayFrame, FlowReadError> {
        let given: Result<FlowDayFrame, FlowReadError>
        do throws(FlowReadError) {
            given = try await .success(store.frame(ofDayFrom: start))
        } catch {
            given = .failure(error)
        }
        try check(ask)
        return given
    }

    /// Ends an ask that nobody waits for any more. A read that was cut off for that reason says that it failed, so this
    /// is looked at before what it says.
    func check(_ ask: Ask) throws(CancellationError) {
        guard !Task.isCancelled, ask.number == asks, edition?.isCurrent != false else { throw CancellationError() }
    }
}

// MARK: - What it gives

private extension StoredDays {
    /// Tells what a part holds and keeps the telling, or gives `nil` when another try is needed, which then does not go
    /// on from the same telling.
    func take(
        _ part: DayTeller.Part,
        in book: DayBook,
        after from: Kept?,
        because closed: PastClosed? = nil,
        _ ask: Ask
    ) -> DayTelling? {
        var teller = from?.teller ?? DayTeller(book: book, names: names)
        let now = DayBook(midnight: ask.midnight, part.frame, edition: book.ledger.edition, by: book.clock)
        guard dayStart(ask.moment) == ask.midnight, renamed == ask.names, now == book,
              let told = teller.take(part, at: ask.moment)
        else {
            kept.removeAll { $0.position == from?.position }
            return nil
        }
        let hasMore = part.connections?.hasMore ?? false
        let given = Kept(
            book: book,
            mark: from.map { $0.mark + (told.isMore || hasMore ? 1 : 0) } ?? 1,
            read: part.connections?.to,
            teller: teller,
            frame: part.frame,
            names: ask.names
        )
        kept = [from ?? ofTheSameDay(as: given), given].compactMap(\.self)
        return telling(given, after: from, told.inputs, hasMore: hasMore, because: closed)
    }

    /// The telling before a new book, where the page may still go on from it, as when it drops the new one's: it is of
    /// the same day, by the same names. Of a day that is over or erased nothing is kept from then on.
    func ofTheSameDay(as given: Kept) -> Kept? {
        kept.last.flatMap { $0.book.isSameDay(as: given.book) && $0.names == given.names ? $0 : nil }
    }

    /// Leaves the page what it has where the store could not be read: how far the day was read is as it was, and only
    /// the moment is new. A page that has nothing gets a day with nothing in it.
    func stays(at from: Kept?, because error: FlowReadError, _ ask: Ask) -> DayTelling {
        guard let from else { return nothingRead(at: ask.moment, because: PastClosed(error)) }
        return telling(from, after: from, [from.teller.watermark(at: ask.moment)], because: PastClosed(error))
    }

    /// A day of which nothing could be read. It is not kept, so the next ask begins another.
    func nothingRead(at moment: Date, because closed: PastClosed) -> DayTelling {
        kept = []
        editions += 1
        let book = LedgerBook(midnight: dayStart(moment), erased: nil, edition: editions)
        return DayTelling(
            nothingReadOf: book, at: moment, because: closed, DayCoverage(sources),
            sessions: DaySessions(notReadBy: names)
        )
    }

    func telling(
        _ given: Kept,
        after from: Kept?,
        _ inputs: [BurstGrouper.Input],
        hasMore: Bool = false,
        because closed: PastClosed?
    ) -> DayTelling {
        let runs = given.frame.runs
        // How connections are learned of is said of now: by what is read, or was read last.
        let goingOn = runs.filter { $0.progress.ended == nil }
        let now = (goingOn.isEmpty ? runs : goingOn).map(\.run)
        return DayTelling(
            inputs: LedgerInputs(
                of: given.book.ledger,
                after: from?.position,
                mark: given.mark,
                inputs: inputs,
                now.isEmpty ? DayCoverage(sources) : DayCoverage([], runs: now),
                hasMore: hasMore
            ),
            begun: SessionStart.stored(given.frame, in: given.book, names: names),
            sessions: DaySessions(given.frame, by: given.book.clock, names: names, apps: given.teller.apps),
            coverage: DayCoverage(sources, runs: runs.map(\.run)),
            closed: closed,
            unreadable: given.teller.unreadable
        )
    }
}

private extension DayTeller.Part {
    init(_ part: FlowDayPart, after position: FlowDayPosition?) {
        frame = part.frame
        connections = DayTeller.Connections(
            page: part.page, from: position, to: part.position, hasMore: part.hasMore
        )
    }
}
