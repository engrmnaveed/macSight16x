// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// One line's chart over System's range: the series and note `HistorySeries` works out from the store and the
/// sampler's tail, and what is drawn between two of those (docs/engineering/views.md §8.6, §11).
///
/// Working a series out costs about half a millisecond a line, too much to repeat at every wakeup for seven lines, and
/// a longer range changes visibly only when the store is read again (a column is 157 seconds at 24 hours). So the
/// series is worked out when the store is read: when System is shown, when the range changes, at least once a minute,
/// and when the clock goes back. Between two of those, a longer range draws it as it was worked out. The hour, whose
/// column is a few seconds, draws it with the readings that came since added as they were read
/// (`HistorySeries.rawSteps`, the same rules: a break at a gap, at a reading that gave nothing or cannot be right,
/// between two readings twice the slowest interval apart, and for a source that stopped), so its line reaches now at
/// every wakeup, and with nothing the last working-out held from before where a working-out now begins, so it meets
/// the window's left edge as that would. The note is the one worked out last.
struct SystemChart: Sendable {
    /// Where the sampler's tail of a line begins, at or before now: what decides where a working-out of the hour begins
    /// and how much of the store it takes.
    struct TailStart: Sendable, Equatable {
        /// Its first reading.
        let reading: Date?

        /// Its first reading or gap (`HistoryTail.coverageStart`).
        let record: Date?

        /// Where a tail begins at a time.
        init(of tail: HistoryTail, at now: Date) {
            reading = tail.series.points.first.flatMap { $0.time <= now ? $0.time : nil }
            record = tail.coverageStart(at: now)
        }

        /// Makes one from its two times.
        init(reading: Date?, record: Date?) {
            self.reading = reading
            self.record = record
        }
    }

    /// The range it was worked out for.
    let range: ChartRange

    /// The series and its note, as worked out.
    let worked: HistorySeries

    /// When it was worked out.
    let workedOutAt: Date

    /// The tail's newest point at or before then: at 1 h, readings after it are added as read.
    let anchor: Date?

    /// Where the tail it was worked out from began.
    let start: TailStart

    /// Whether that tail reached the window's start, so the hour took nothing from the store (ruling C4).
    let reachedStart: Bool

    /// How long the store's buckets were, when the series took any.
    let storeResolution: HistoryResolution?

    /// Works a chart out over a range ending now.
    init(range: ChartRange, now: Date, unit: VitalUnit, stored: StoredHistory, tail: HistoryTail) {
        self.range = range
        worked = HistorySeries(range: range, now: now, unit: unit, stored: stored, tail: tail)
        workedOutAt = now
        anchor = tail.series.current(at: now)?.time
        start = TailStart(of: tail, at: now)
        reachedStart = tail.reaches(range.window(endingAt: now).start, at: now)
        storeResolution = reachedStart ? nil : stored.recorded?.resolution
    }

    /// Whether the chart must be worked out again for the tail it has now: its range changed, or it was worked out
    /// before the tail held any reading and one has come since, which changes where its record begins.
    func isStale(for range: ChartRange, hasReading: Bool) -> Bool {
        range != self.range || (anchor == nil && hasReading)
    }

    /// Whether the line drawn now, the series as worked out with the readings since added, is the one working it out
    /// again would draw. At 1 h, so long as what decides how much of the store a working-out takes is unchanged:
    /// whether the tail reaches the window's start, and, when it does not, where the tail begins. At longer ranges the
    /// series is drawn as worked out.
    func stitches(_ start: TailStart, startTolerance: TimeInterval, at now: Date) -> Bool {
        guard range == .lastHour else { return true }
        let windowStart = range.window(endingAt: now).start
        let reaches = start.record.map { $0 <= windowStart.addingTimeInterval(startTolerance) } ?? false
        return reaches == reachedStart && (reaches || start.record == self.start.record)
    }

    /// What the chart draws now. At 1 h, the series as worked out up to its anchor, from where a working-out now
    /// begins, then the tail's readings since, with their breaks; `tail` need hold only what came from the anchor on,
    /// and `start` says where the whole tail begins. At longer ranges, the series as worked out. The newest point is
    /// held to now only when it is the tail's newest reading, as `HistorySeries` holds it.
    func series(tail: HistoryTail, unit: VitalUnit, now: Date, start: TailStart) -> VitalSeries {
        guard range == .lastHour, let anchor, now > workedOutAt else { return worked.series }
        let (steps, gaps) = HistorySeries.rawSteps(of: tail, unit: unit, from: anchor, now: now)
        let begins = beginning(now: now, start: start)
        // The worked series' own ending after its anchor, a stretch it judged silent, is judged again from the tail.
        let points = worked.series.points.filter { $0.time <= anchor && $0.time >= begins }
            + steps.compactMap(\.point).filter { $0.time > anchor }
        let current = tail.series.current(at: now)
        let read = HistorySeries.value(of: current, unit: unit)
        let holds = points.last.map { last in
            last.time == current?.time && (read == nil || HistorySeries.value(of: last, unit: unit) == read)
        } ?? false
        let allGaps = worked.series.gaps + gaps.filter { !worked.series.gaps.contains($0) }
        return VitalSeries(readInterval: holds ? tail.series.readInterval : nil, points: points, gaps: allGaps)
    }

    /// Where a working-out of the hour now begins: with the store's bucket before the window's, when the series took
    /// the store, otherwise with the tail's first reading. The tail's readings before it, which the sampler has let go
    /// since, and the store's buckets before it, would draw the line to the window's left edge from a point a
    /// working-out now does not have.
    private func beginning(now: Date, start: TailStart) -> Date {
        guard let storeResolution else { return start.reading ?? .distantFuture }
        let windowStart = range.window(endingAt: now).start
        return storeResolution.bucketStart(containing: windowStart.addingTimeInterval(-storeResolution.interval))
    }
}
