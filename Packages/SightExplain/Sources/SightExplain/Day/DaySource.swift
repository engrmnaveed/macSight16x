// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet
import Synchronization

/// Where a page reads the day from: demo mode's sample day, or the store's (`StoredDays`). Nothing after it knows
/// which.
///
/// Each page has one of its own, since a source goes on from where the page that asks stands.
public struct DaySource: Sendable {
    /// What the sources of this build can know of a connection, for a page to lay itself out before its first read.
    public let coverage: DayCoverage
    public var stored: StoredDays? {
        current?()?.store ?? store
    }

    private let store: StoredDays?
    private var current: (@Sendable () -> DaySource?)?
    public let browsers: BrowserSessions
    private final class Cursor: Sendable {
        let request = Mutex(0)
    }

    private let cursor = Cursor()

    /// Separate cursors over the same day use the same browser classifications.
    public func sharing(_ browsers: BrowserSessions) -> Self {
        precondition(stored == nil || browsers === self.browsers)
        if let current {
            precondition(browsers === self.browsers)
            return Self(browsers: browsers, coverage: coverage, current: current, state: observer)
        }
        return Self(browsers: browsers, coverage: coverage, tell: telling, state: observer, stored: stored)
    }

    /// Fixture and demo feeds may read the same value independently. Live feeds have
    /// separate StoredDays as well, since those hold the saved positions.
    public var separateCursor: Self {
        sharing(browsers)
    }

    private let telling: @Sendable (LedgerPosition?, Date) async throws -> DayTelling
    private let observer: @Sendable () async -> ObserverState

    public init(
        browsers: BrowserSessions.Sample, coverage: DayCoverage,
        tell: @escaping @Sendable (LedgerPosition?, Date) async throws -> DayTelling,
        state: @escaping @Sendable () async -> ObserverState
    ) {
        self.init(browsers: BrowserSessions(browsers), coverage: coverage, tell: tell, state: state)
    }

    /// Makes a source.
    ///
    /// - Parameters:
    ///   - coverage: What its sources can know.
    ///   - tell: What the day has gained since a position, as it stood at a moment, or the day from its start when
    ///     there is no position or what was told up to it no longer holds (`LedgerInputs`). It throws only when the
    ///     answer is wanted no longer: its task was cancelled, or the same page has asked again.
    ///   - state: What the source of connections is doing now.
    public init(
        browsers: BrowserSessions, coverage: DayCoverage,
        tell: @escaping @Sendable (LedgerPosition?, Date) async throws -> DayTelling,
        state: @escaping @Sendable () async -> ObserverState,
        stored: StoredDays? = nil
    ) {
        precondition(stored == nil || !browsers.isSample)
        self.browsers = browsers
        self.coverage = coverage
        store = stored
        telling = tell
        observer = state
    }

    /// A window can outlive a change of lists or open before there is a store. Each ask uses one installed reader.
    public init(
        browsers: BrowserSessions, coverage: DayCoverage, current: @escaping @Sendable () -> DaySource?,
        state: @escaping @Sendable () async -> ObserverState
    ) {
        self.init(browsers: browsers, coverage: coverage, tell: { position, moment in
            guard let source = current(), source.browsers === browsers else { throw CancellationError() }
            return try await source.telling(position, moment)
        }, state: state)
        self.current = current
    }

    /// What the day has gained since a position, as it stood at a moment. While the answer's inputs have more
    /// (`LedgerInputs.hasMore`), the page asks again at once and shows nothing yet.
    public func tell(from position: LedgerPosition?, at moment: Date) async throws -> DayTelling {
        try Task.checkCancellation()
        let day = browsers.edition.day
        let request = cursor.request.withLock {
            $0 += 1
            return $0
        }
        let answer = try await telling(position, moment)
        guard let changed = browsers.learn(
            answer.sessions.browsers,
            of: day,
            current: { cursor.request.withLock { $0 == request } }
        )
        else { throw CancellationError() }
        if changed {
            await browsers.reset(keepingLook: true, after: day)
        }
        return answer
    }

    /// What the source of connections is doing now.
    public func state() async -> ObserverState {
        await observer()
    }

    /// The source where the store did not open: a day with nothing in it that says why (`PastClosed.notOpened`). What
    /// is live goes on, so the state is asked for as ever. `names` are those a stored day would have now: where they
    /// recognize nobody, no agent is found for that reason.
    public static func notOpened(
        browsers: BrowserSessions, sources: [ProviderCapabilities],
        names: @escaping @Sendable () async -> DayNames,
        dayStart: @escaping @Sendable (Date) -> Date,
        state: @escaping @Sendable () async -> ObserverState
    ) -> DaySource {
        let coverage = DayCoverage(sources)
        return DaySource(
            browsers: browsers, coverage: coverage,
            tell: { position, moment in
                // One book for the whole day, so that the page keeps what it shows.
                let book = LedgerBook(midnight: dayStart(moment), erased: nil, edition: 1)
                return await DayTelling(
                    nothingReadOf: book,
                    after: position?.book == book ? position : nil,
                    at: moment,
                    because: .notOpened,
                    coverage,
                    sessions: DaySessions(notReadBy: names())
                )
            },
            state: state
        )
    }
}
