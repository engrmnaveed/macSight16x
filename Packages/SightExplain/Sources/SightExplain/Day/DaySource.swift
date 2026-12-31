// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet

/// Where a page reads the day from: demo mode's sample day, or the store's (`StoredDays`). Nothing after it knows
/// which.
///
/// Each page has one of its own, since a source goes on from where the page that asks stands.
public struct DaySource: Sendable {
    /// What the sources of this build can know of a connection, for a page to lay itself out before its first read.
    public let coverage: DayCoverage
    public private(set) var stored: StoredDays?
    public private(set) var browsers = BrowserSessions()

    /// Separate cursors over the same day use the same browser classifications.
    public func sharing(_ browsers: BrowserSessions) -> Self {
        var copy = self
        copy.browsers = browsers
        return copy
    }

    private let telling: @Sendable (LedgerPosition?, Date) async throws -> DayTelling
    private let observer: @Sendable () async -> ObserverState

    /// Makes a source.
    ///
    /// - Parameters:
    ///   - coverage: What its sources can know.
    ///   - tell: What the day has gained since a position, as it stood at a moment, or the day from its start when
    ///     there is no position or what was told up to it no longer holds (`LedgerInputs`). It throws only when the
    ///     answer is wanted no longer: its task was cancelled, or the same page has asked again.
    ///   - state: What the source of connections is doing now.
    public init(
        coverage: DayCoverage,
        tell: @escaping @Sendable (LedgerPosition?, Date) async throws -> DayTelling,
        state: @escaping @Sendable () async -> ObserverState,
        stored: StoredDays? = nil
    ) {
        self.coverage = coverage
        self.stored = stored
        telling = tell
        observer = state
    }

    /// What the day has gained since a position, as it stood at a moment. While the answer's inputs have more
    /// (`LedgerInputs.hasMore`), the page asks again at once and shows nothing yet.
    public func tell(from position: LedgerPosition?, at moment: Date) async throws -> DayTelling {
        let day = browsers.day
        let answer = try await telling(position, moment)
        await browsers.include(answer.sessions.browsers, of: day)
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
        sources: [ProviderCapabilities],
        names: @escaping @Sendable () async -> DayNames,
        dayStart: @escaping @Sendable (Date) -> Date,
        state: @escaping @Sendable () async -> ObserverState
    ) -> DaySource {
        let coverage = DayCoverage(sources)
        return DaySource(
            coverage: coverage,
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
