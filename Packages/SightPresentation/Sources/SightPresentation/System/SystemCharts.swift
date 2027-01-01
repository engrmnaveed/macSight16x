// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// The chart of each line of the shown page over System's range, what of the store each was worked out from, and when
/// the store was last asked (docs/engineering/views.md §11). `SystemChartKeeper` decides when each changes.
struct SystemCharts: Sendable {
    /// How long ago the store may have been asked before a wakeup works the charts out again: under a minute, so a note
    /// is never older than a minute while the sampler wakes every second.
    static let age: TimeInterval = 59

    /// Each line's chart.
    private(set) var charts: [SystemLine: SystemChart] = [:]

    /// What of the store each line's chart was worked out from.
    private(set) var stored: [SystemLine: StoredHistory] = [:]

    /// Independent of the plotted range. A locally covered hour says nothing about the last failed read.
    private var failed: Set<SystemLine> = []

    /// The question `stored` answers, or `nil` before the first working-out.
    private(set) var question: SystemHistoryReader.Question?

    /// What was last asked, and when: the last time the charts were due.
    private(set) var asked: (question: SystemHistoryReader.Question, at: Date)?

    /// Whether the charts are due at a time: never asked for yet, for another range or another state of the history
    /// handle, `age` or more since the last time, or "now" earlier than the last time, as when the Mac's clock is set
    /// back.
    func areDue(_ question: SystemHistoryReader.Question, now: Date) -> Bool {
        guard let asked, asked.question == question else { return true }
        let age = now.timeIntervalSince(asked.at)
        return age < 0 || age >= Self.age
    }

    /// Marks the charts as asked for at a time.
    mutating func markAsked(_ question: SystemHistoryReader.Question, at time: Date) {
        asked = (question, time)
    }

    /// A discarded reply leaves the next external event to ask again.
    mutating func leaveDue() {
        asked = nil
    }

    /// Whether there are charts that can be drawn on at a time: worked out, for its range, and not after it.
    func fit(_ readings: SystemReadings) -> Bool {
        !charts.isEmpty && charts.values.allSatisfy { chart in
            chart.range == readings.range && chart.workedOutAt <= readings.now
        }
    }

    /// Keep the words of a failed read until this store answers, even for a new range. Only the same range
    /// can reuse the actual readings.
    func lastAnswer(to question: SystemHistoryReader.Question, of line: SystemLine, at now: Date) -> StoredHistory {
        guard question.generation == self.question?.generation else { return .notAnswered }
        if failed.contains(line) {
            return .readFailed
        }
        // After a rollback the window begins earlier. The first bucket we asked for on the later clock
        // cannot tell us where the record starts.
        guard question == self.question, let chart = charts[line], chart.workedOutAt <= now,
              let last = stored[line], last != .notRead else { return .notAnswered }
        return last
    }

    /// The sampler's tail of each line whose source can read, as its chart takes it. Off the main actor: an hour is
    /// 3,600 points a line.
    @concurrent
    static func lineTails(_ readings: SystemReadings, tails: SystemTails) async -> [SystemLine: HistoryTail] {
        var lineTails: [SystemLine: HistoryTail] = [:]
        for line in tails.lines where readings.capabilities[line.source]?.isAvailable == true {
            lineTails[line] = readings.line(line, tails: tails, from: nil).tail
        }
        return lineTails
    }

    /// These charts worked out again for each of the page's lines, from its tail (none for a line whose source cannot
    /// read) and what the store gave for a question. Off the main actor: about half a millisecond a line.
    @concurrent
    func workedOut(
        _ readings: SystemReadings,
        lines: [SystemLine],
        tails: [SystemLine: HistoryTail],
        stored: [SystemLine: StoredHistory],
        for question: SystemHistoryReader.Question
    ) async -> SystemCharts {
        var next = self
        if self.question?.generation != question.generation {
            next.failed = []
        }
        for (line, answer) in stored {
            switch answer {
            case .readFailed: next.failed.insert(line)
            case .recorded, .unavailable: next.failed.remove(line)
            case .notRead, .notAnswered: break
            }
        }
        next.question = question
        next.stored = stored
        // A source became available while the store read the other lines. Nothing is known about this one yet.
        // Leave the charts due for the next wakeup. Drawing an answer must never itself start another read.
        for line in tails.keys where stored[line] == nil {
            next.stored[line] = next.failed.contains(line) ? .readFailed : .notAnswered
            next.asked = nil
        }
        next.charts = [:]
        for line in lines {
            next.charts[line] = SystemChart(
                range: readings.range,
                now: readings.now,
                unit: line.unit,
                stored: next.stored[line] ?? .notRead,
                tail: tails[line] ?? .empty
            )
        }
        return next
    }

    /// Whether every chart can be drawn now as worked out with the readings since added, as working it out again
    /// would draw it (`SystemChart.stitches`). When one cannot, as when its tail first reaches the hour's start after a
    /// launch, the charts are worked out again.
    func stitch(_ readings: SystemReadings, tails: SystemTails) -> Bool {
        charts.allSatisfy { line, chart in
            // A source may first become available after the store answered about the other lines.
            if stored[line] == nil, readings.capabilities[line.source]?.isAvailable == true {
                return false
            }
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
