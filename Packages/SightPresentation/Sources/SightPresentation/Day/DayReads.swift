// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Which read of a page's day counts, and for how long: the rules the Activity and Network feeds share
/// (docs/engineering/views.md §15.4).
///
/// - **The last one asked for, alone.** Asking for a read tells the one that is out to stop, as hiding and closing the
///   page do, and never waits for it. Each has a number, and one with another number than the last is stale.
/// - **Each part of a day has a limit** (`limit`), which begins again as a part comes (`moved(_:)`). A source that is
///   past it is told to stop and dropped, and the page says so.
/// - **Each read is of one day.** The day begins again at an erase and at midnight (`beginAgain()`), and a read finds
///   out by itself that the date is another than at the last one (`isAnotherDate(_:)`).
/// - **A page that is told of new data** lets a read that is out finish and has one more follow it
///   (`hasNewData()`, `takeNewer()`): one that takes longer than the time between two calls would otherwise never be
///   shown.
@MainActor
final class DayReads {
    /// How long a source may take over each part of a day before the page says that the day could not be read. It is
    /// well under the minute between two reads, so the next read never cuts off a slow one that came in one part.
    nonisolated static let partLimit = Duration.seconds(10)

    /// The calendar that says which day a moment is of, as the words' own does.
    private let calendar: Calendar
    private let waitForLimit: @Sendable () async -> Void

    /// The number of the last read asked for, or a later one once it was dropped.
    private var latest = 0
    /// Whether a read is out that is still the last one asked for.
    private(set) var isOut = false
    /// Whether new data came while a read was out, so that another has to follow it.
    private var hasNewer = false
    /// The last read asked for, and the wait for its limit. Tests wait for them.
    private(set) var reading: Task<Void, Never>?
    private(set) var limit: Task<Void, Never>?
    private var isLate: (@MainActor (Int) -> Void)?

    /// The request that dropped this page's earlier work, including a local cancellation or a change of notice.
    private(set) var day = 0
    /// The date the day was last read on, as the calendar had it then, or `nil` while it was not read. It is not the
    /// moment, whose date changes when the Mac goes to another time zone.
    private var dateRead: DateComponents?

    /// How many reads were started, and how many finished: for tests and measurement.
    private(set) var started = 0
    private(set) var finished = 0

    /// Makes the reads of a page that has none out. `waitForLimit` returns once a part's limit has passed, or when its
    /// task is cancelled: a test passes one it ends itself.
    init(calendar: Calendar, waitForLimit: @escaping @Sendable () async -> Void) {
        self.calendar = calendar
        self.waitForLimit = waitForLimit
    }

    /// Waits as long as a source may take over a part, on a clock that stands still while the Mac sleeps.
    nonisolated static func waitForPartLimit() async {
        try? await Task.sleep(for: partLimit, tolerance: .seconds(1), clock: .suspending)
    }

    /// Whether a moment is of another date than the last read's, where the Mac is now.
    func isAnotherDate(_ moment: Date) -> Bool {
        dateRead.map { $0 != date(of: moment) } ?? false
    }

    /// The date of a moment, whole, so that the same day of another month is another date.
    private func date(of moment: Date) -> DateComponents {
        calendar.dateComponents([.era, .year, .month, .day], from: moment)
    }

    /// Asks for a read of the day at a moment, which is given its number and ends with `finish(_:)`, and has `isLate`
    /// told of that number if a part's limit passes first.
    func ask(
        at moment: Date,
        _ read: @escaping @MainActor (Int) async -> Void,
        isLate: @escaping @MainActor (Int) -> Void
    ) {
        drop()
        dateRead = date(of: moment)
        let request = latest
        isOut = true
        self.isLate = isLate
        reading = Task { await read(request) }
        waitForPart(of: request)
    }

    /// Whether a read is still the last one asked for, and so is started.
    func begin(_ request: Int) -> Bool {
        guard request == latest else { return false }
        started += 1
        return true
    }

    /// The source has given a part of the day and has more to give: it has as long for the next.
    func moved(_ request: Int) {
        guard request == latest, isOut else { return }
        limit?.cancel()
        waitForPart(of: request)
    }

    /// A read has ended. Says whether it is still the last one asked for: one that was read whole can be stale all the
    /// same, dropped after that and before the main actor came to it.
    func finish(_ request: Int) -> Bool {
        finished += 1
        guard request == latest else { return false }
        isOut = false
        limit?.cancel()
        return true
    }

    /// Gives a read up that is still the last one asked for, and says whether it was.
    func giveUp(_ request: Int) -> Bool {
        guard request == latest else { return false }
        drop()
        return true
    }

    /// Makes whatever is being read stale and tells its source to stop. It never waits for it.
    func drop() {
        latest += 1
        isOut = false
        hasNewer = false
        reading?.cancel()
        limit?.cancel()
    }

    /// Goes over to another day: what is out is dropped, and the next read is of the new one.
    func beginAgain() {
        drop()
        dateRead = nil
        day = latest
    }

    /// The day has new data. Says whether to read it now, or, with a read out, notes that one more has to follow it.
    func hasNewData() -> Bool {
        hasNewer = isOut
        return !isOut
    }

    /// Whether new data came while the read that has just ended was out, which the read that follows takes in.
    func takeNewer() -> Bool {
        defer { hasNewer = false }
        return hasNewer
    }

    private func waitForPart(of request: Int) {
        let waitForLimit = waitForLimit
        limit = Task { [weak self] in
            await waitForLimit()
            guard !Task.isCancelled else { return }
            self?.isLate?(request)
        }
    }
}
