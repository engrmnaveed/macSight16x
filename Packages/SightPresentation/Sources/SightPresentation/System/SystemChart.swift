// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// One line's chart over System's range: the series and note `HistorySeries` works out from the store and the
/// sampler's tail, and what is drawn between two of those (docs/engineering/views.md §8.6, §10).
///
/// Working a series out costs about half a millisecond a line, too much to repeat at every wakeup for seven lines, and
/// a longer range changes visibly only when the store is read again (a column is 157 seconds at 24 hours). So the
/// series is worked out when the store is read: when System is shown, when the range changes and once a minute.
/// Between two of those, a longer range draws it as it was worked out. The hour, whose column is a few seconds, draws
/// it with the readings that came since added as they were read (`HistorySeries.rawSteps`, the same rules: a break at a
/// gap, at a reading that gave nothing or cannot be right, between two readings twice the slowest interval apart, and
/// for a source that stopped), so its line reaches now at every wakeup. The note is the one worked out last: never
/// older than a minute.
struct SystemChart: Sendable {
    /// The range it was worked out for.
    let range: ChartRange

    /// The series and its note, as worked out.
    let worked: HistorySeries

    /// When it was worked out.
    let workedOutAt: Date

    /// The tail's newest point at or before then: at 1 h, readings after it are added as read.
    let anchor: Date?

    /// Works a chart out over a range ending now.
    init(range: ChartRange, now: Date, unit: VitalUnit, stored: StoredHistory, tail: HistoryTail) {
        self.range = range
        worked = HistorySeries(range: range, now: now, unit: unit, stored: stored, tail: tail)
        workedOutAt = now
        anchor = tail.series.current(at: now)?.time
    }

    /// Whether the chart must be worked out again for the tail it has now: its range changed, or it was worked out
    /// before the tail held any reading and one has come since, which changes where its record begins.
    func isStale(for range: ChartRange, tail: HistoryTail, at now: Date) -> Bool {
        range != self.range || (anchor == nil && tail.series.current(at: now) != nil)
    }

    /// What the chart draws now. At 1 h, the series as worked out up to its anchor, then the tail's readings since,
    /// with their breaks; `tail` need hold only what came from the anchor on. At longer ranges, the series as worked
    /// out. The newest point is held to now only when it is the tail's newest reading, as `HistorySeries` holds it.
    func series(tail: HistoryTail, unit: VitalUnit, now: Date) -> VitalSeries {
        guard range == .lastHour, let anchor, now > workedOutAt else { return worked.series }
        let (steps, gaps) = HistorySeries.rawSteps(of: tail, unit: unit, from: anchor, now: now)
        // The worked series' own ending after its anchor, a stretch it judged silent, is judged again from the tail.
        let points = worked.series.points.filter { $0.time <= anchor }
            + steps.compactMap(\.point).filter { $0.time > anchor }
        let current = tail.series.current(at: now)
        let read = HistorySeries.value(of: current, unit: unit)
        let holds = points.last.map { last in
            last.time == current?.time && (read == nil || HistorySeries.value(of: last, unit: unit) == read)
        } ?? false
        let allGaps = worked.series.gaps + gaps.filter { !worked.series.gaps.contains($0) }
        return VitalSeries(readInterval: holds ? tail.series.readInterval : nil, points: points, gaps: allGaps)
    }
}
