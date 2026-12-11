// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// The chart of each line of the shown page over System's range, the store's last answer for each, and which state of
/// the history handle that answer came from (docs/engineering/views.md §11).
struct SystemCharts: Sendable {
    /// How old the charts may grow before a wakeup works them out again: under a minute, so a note is never older
    /// than a minute while the sampler wakes every second.
    static let age: TimeInterval = 59

    /// Each line's chart.
    private(set) var charts: [SystemLine: SystemChart] = [:]

    /// The store's last answer for each line.
    private(set) var stored: [SystemLine: StoredHistory] = [:]

    /// The history handle's generation the answer came from, or `nil` before the first.
    private(set) var generation: Int?

    /// Whether the charts must be worked out again now: never yet, for another range, for another state of the
    /// history handle, `age` or more since the last time, or "now" earlier than the last time, as when the Mac's
    /// clock is set back. (A page's first round always works its charts out, so another page's are never drawn on.)
    func areDue(range: ChartRange, now: Date, generation: Int) -> Bool {
        charts.isEmpty || generation != self.generation || charts.values.contains { chart in
            let age = now.timeIntervalSince(chart.workedOutAt)
            return chart.range != range || age < 0 || age >= Self.age
        }
    }

    /// The chart of each line the tails keep (the shown page's), worked out from the sampler's tails and, unless the
    /// tails cover the range, the store: not asked while it opens (nothing can be said to be missing yet), unavailable
    /// when closed. Returns them and whether the store was read.
    static func workedOut(
        _ readings: SystemReadings,
        tails: SystemTails,
        history: VitalsHistoryHandle
    ) async -> (charts: SystemCharts, readStore: Bool) {
        let (state, generation) = history.current
        var lineTails: [SystemLine: HistoryTail] = [:]
        for line in tails.lines where readings.capabilities[line.source]?.isAvailable == true {
            lineTails[line] = readings.line(line, tails: tails, from: nil).tail
        }
        var next = SystemCharts()
        next.generation = generation
        next.stored = Dictionary(uniqueKeysWithValues: tails.lines.map { ($0, StoredHistory.notRead) })
        var readStore = false
        if let request = HistorySeries.request(
            for: readings.range,
            now: readings.now,
            tails: Array(lineTails.values)
        ) {
            switch state {
            case .opening:
                break
            case .closed:
                for line in lineTails.keys {
                    next.stored[line] = .unavailable
                }
            case let .open(store):
                readStore = true
                let lines = Array(lineTails.keys)
                let answer = await HistorySeries.read(request, of: lines.map(\.metric), from: store)
                for line in lines {
                    next.stored[line] = answer[line.metric] ?? .readFailed
                }
            }
        }
        for line in tails.lines {
            next.charts[line] = SystemChart(
                range: readings.range,
                now: readings.now,
                unit: line.unit,
                stored: next.stored[line] ?? .notRead,
                tail: lineTails[line] ?? .empty
            )
        }
        return (next, readStore)
    }

    /// Whether every chart can be drawn now as worked out with the readings since added, as working it out again
    /// would draw it (`SystemChart.stitches`). When one cannot, as when its tail first reaches the hour's start after a
    /// launch, the charts are worked out again.
    func stitch(_ readings: SystemReadings, tails: SystemTails) -> Bool {
        charts.allSatisfy { line, chart in
            let (start, tolerance) = readings.tailStart(of: line, tails: tails)
            return chart.stitches(start, startTolerance: tolerance, at: readings.now)
        }
    }

    /// These charts with each one worked out before its tail held any reading worked out again, from the store's last
    /// answer, once one has come: where its record begins has changed.
    func reworkingStale(_ readings: SystemReadings, tails: SystemTails) -> SystemCharts {
        var next = self
        for (line, chart) in charts {
            let hasReading = readings.tailStart(of: line, tails: tails).start.reading != nil
            guard chart.isStale(for: readings.range, hasReading: hasReading) else { continue }
            next.charts[line] = SystemChart(
                range: readings.range,
                now: readings.now,
                unit: line.unit,
                stored: stored[line] ?? .notRead,
                tail: readings.line(line, tails: tails, from: nil).tail
            )
        }
        return next
    }

    /// Each line that has a chart as the view takes it: the value now from the sampler, the series its chart draws
    /// now, its note.
    func lines(_ readings: SystemReadings, tails: SystemTails) -> [SystemLine: SystemMetricLine] {
        var lines: [SystemLine: SystemMetricLine] = [:]
        for (line, chart) in charts {
            let (recent, tail) = readings.line(line, tails: tails, from: chart.anchor)
            let start = readings.tailStart(of: line, tails: tails).start
            lines[line] = SystemMetricLine(
                now: recent,
                history: chart.series(tail: tail, unit: line.unit, now: readings.now, start: start),
                note: chart.worked.note
            )
        }
        return lines
    }
}
