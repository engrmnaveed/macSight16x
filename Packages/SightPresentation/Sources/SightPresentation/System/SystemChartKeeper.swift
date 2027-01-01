// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI
import SightVitals

/// Keeps the charts of System's shown page for the feed (docs/engineering/views.md §11.4): at each of the feed's rounds
/// it decides whether they are drawn on or worked out again, and from what of the store. The store is read beside the
/// rounds (`SystemHistoryReader`), never in one, so what a wakeup publishes never waits for it.
@MainActor
final class SystemChartKeeper {
    /// How old an answer may be when it is drawn. One that comes long after its read's deadline ends where the store
    /// did when asked, and the sampler holds an hour: past that, the time between the two would be drawn as a break in
    /// which nothing was read. Half an hour leaves room for what the store had yet to record.
    static let oldestAnswer: TimeInterval = 1800

    /// Reads the store: its deadline is a test's to end.
    let reader = SystemHistoryReader()
    private var charts = SystemCharts()

    /// The store's answer that no round has drawn yet.
    private var answer: SystemHistoryReader.Answer?

    /// Counts the resets, so a working-out begun for charts since let go of is dropped.
    private var epoch = 0

    /// Told when the store has answered, or its read's deadline has passed: the charts can be worked out from that.
    var onAnswer: @MainActor () -> Void = {}

    /// How often the charts were worked out: for tests and measurement.
    private(set) var timesWorkedOut = 0

    /// How many reads of the store were started: for tests and measurement.
    var storeReads: Int {
        reader.reads
    }

    /// Whether an answer of the store is awaited: one comes, or its deadline passes.
    var isReadingStore: Bool {
        reader.isAwaiting
    }

    /// Whether the store has given an answer that no round has drawn yet.
    var hasAnswer: Bool {
        answer != nil
    }

    /// Lets go of the charts and of any read under way: the page was hidden, left or closed, or what they were worked
    /// out from was erased.
    func reset() {
        epoch += 1
        reader.cancel()
        answer = nil
        charts = SystemCharts()
    }

    /// Whether the charts over a range are due at a time (`SystemCharts.areDue(_:now:)`).
    func areDue(range: ChartRange, now: Date, history: VitalsHistoryHandle) -> Bool {
        charts.areDue(.init(range: range, generation: history.current.generation), now: now)
    }

    /// Each line as the view takes it.
    func lines(_ readings: SystemReadings, tails: SystemTails) -> [SystemLine: SystemMetricLine] {
        charts.lines(readings, tails: tails)
    }

    /// Brings the charts up to a round's "now": worked out again when they are due, when the store has answered, or
    /// when they cannot be drawn on, and otherwise left to be drawn on.
    ///
    /// When they are due and the store is needed, it is asked and not waited for. A round that must publish, a wakeup's
    /// or a pass's, then has its charts worked out from the store's last answer for the range. A round asked for the
    /// charts alone is put off: the store's answer asks for the round that publishes, unless a wakeup comes first.
    ///
    /// **A round that draws an answer never asks the store**, whatever it finds due: the answer would ask for a round,
    /// which would ask the store, without end when each round finds the charts due. It leaves the time the store was
    /// last asked as it was, so what is due by time is asked for at the next wakeup or refresh.
    ///
    /// - Returns: whether to publish: not when the round is put off, nor when the page has gone meanwhile.
    func bringUpToDate(
        _ readings: SystemReadings,
        tails: SystemTails,
        history: VitalsHistoryHandle,
        isDue: Bool,
        mustPublish: Bool,
        onlyHistory: Bool = false
    ) async -> Bool {
        let (state, generation) = history.current
        let question = SystemHistoryReader.Question(range: readings.range, generation: generation)
        let answered: [SystemLine: StoredHistory]? = answer.flatMap { answer in
            guard answer.question == question else { return nil }
            // A wall clock change can invalidate a range of data. A deadline measures waking time alone.
            let age = readings.now.timeIntervalSince(answer.end)
            let hasData = answer.stored.values.contains { $0.recorded != nil }
            return !hasData || (0 ..< Self.oldestAnswer).contains(age) ? answer.stored : nil
        }
        answer = nil
        if onlyHistory, answered == nil {
            charts.leaveDue()
            return false
        }
        // A chart that the readings since cannot be added to as a working-out would draw them: all again.
        let isDue = isDue || !charts.stitch(readings, tails: tails)
        guard isDue || answered != nil || !charts.fit(readings) else {
            charts = charts.reworkingStale(readings, tails: tails)
            return true
        }
        let begun = epoch
        let lineTails = await SystemCharts.lineTails(readings, tails: tails)
        guard begun == epoch else { return false }
        let stored: [SystemLine: StoredHistory]
        if let answered {
            stored = answered
        } else {
            if isDue {
                charts.markAsked(question, at: readings.now)
            }
            let known = known(for: question, at: readings.now, tails: lineTails, state: state)
            guard mustPublish || !known.isAsked else { return false }
            stored = known.stored
        }
        let worked = await charts.workedOut(
            readings,
            lines: tails.lines,
            tails: lineTails,
            stored: stored,
            for: question
        )
        guard begun == epoch else { return false }
        charts = worked
        timesWorkedOut += 1
        return true
    }

    /// What is known of the store now for each line whose source can read, and whether the store is asked for more:
    /// nothing to read when the tails cover the range, not answered while opening, unavailable when opening took
    /// too long or the store closed. When open, its last answer until the next comes or its deadline passes.
    private func known(
        for question: SystemHistoryReader.Question,
        at now: Date,
        tails: [SystemLine: HistoryTail],
        state: VitalsHistoryHandle.State
    ) -> (stored: [SystemLine: StoredHistory], isAsked: Bool) {
        let every = { (stored: StoredHistory) in (stored: tails.mapValues { _ in stored }, isAsked: false) }
        let request = HistorySeries.request(for: question.range, now: now, tails: Array(tails.values))
        guard !tails.isEmpty, let request else {
            reader.cancel()
            return every(.notRead)
        }
        let receive: @MainActor (SystemHistoryReader.Answer) -> Void = { [weak self] answer in
            self?.answer = answer
            self?.onAnswer()
        }
        switch state {
        case .opening:
            reader.ask(question, request, of: Array(tails.keys), from: nil, onAnswer: receive)
            return every(reader.isOverdue ? .unavailable : .notAnswered)
        case .closed:
            reader.cancel()
            return every(.unavailable)
        case let .open(store):
            reader.ask(question, request, of: Array(tails.keys), from: store, onAnswer: receive)
            guard reader.isAwaiting else { return every(.readFailed) }
            let last = Dictionary(uniqueKeysWithValues: tails.keys.map { line in
                (line, charts.lastAnswer(to: question, of: line, at: now))
            })
            return (last, true)
        }
    }
}
