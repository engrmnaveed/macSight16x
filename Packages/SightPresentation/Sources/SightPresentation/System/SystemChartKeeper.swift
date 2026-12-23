// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI
import SightVitals

/// Keeps the charts of System's shown page for the feed (docs/engineering/views.md §11.4): at each of the feed's rounds
/// it decides whether they are drawn on or worked out again, and from what of the store. The store is read beside the
/// rounds (`SystemHistoryReader`), never in one, so what a wakeup publishes never waits for it.
@MainActor
final class SystemChartKeeper {
    private let reader = SystemHistoryReader()
    private var charts = SystemCharts()

    /// The store's answer that no round has drawn yet.
    private var answer: SystemHistoryReader.Answer?

    /// Counts the resets, so a working-out begun for charts since let go of is dropped.
    private var epoch = 0

    /// Told when the store has answered: the charts can be worked out from its answer.
    var onAnswer: @MainActor () -> Void = {}

    /// How often the charts were worked out: for tests and measurement.
    private(set) var timesWorkedOut = 0

    /// How many reads of the store were started: for tests and measurement.
    var storeReads: Int {
        reader.reads
    }

    /// Whether the store is being read, so an answer will come.
    var isReadingStore: Bool {
        reader.question != nil
    }

    /// Whether the store has given an answer that no round has drawn yet.
    var hasAnswer: Bool {
        answer != nil
    }

    /// Lets go of the charts and of any read under way: the page was hidden, left or closed.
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
    /// - Returns: whether to publish: not when the round is put off, nor when the page has gone meanwhile.
    func bringUpToDate(
        _ readings: SystemReadings,
        tails: SystemTails,
        history: VitalsHistoryHandle,
        isDue: Bool,
        mustPublish: Bool
    ) async -> Bool {
        let (state, generation) = history.current
        let question = SystemHistoryReader.Question(range: readings.range, generation: generation)
        let answered = answer.flatMap { $0.question == question ? $0.stored : nil }
        answer = nil
        // A chart that the readings since cannot be added to as a working-out would draw them: all again.
        let isDue = isDue || !charts.stitch(readings, tails: tails)
        guard isDue || answered != nil || !charts.fit(readings) else {
            charts = charts.reworkingStale(readings, tails: tails)
            return true
        }
        let begun = epoch
        let lineTails = await SystemCharts.lineTails(readings, tails: tails)
        guard begun == epoch else { return false }
        if isDue {
            charts.markAsked(question, at: readings.now)
        }
        var stored = answered ?? [:]
        if isDue || answered == nil {
            let known = known(for: question, at: readings.now, tails: lineTails, state: state)
            guard mustPublish || answered != nil || !known.isAsked else { return false }
            stored = answered ?? known.stored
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
    /// nothing to read when the tails cover the range; not answered while it opens; unavailable when closed; and when
    /// open its last answer for the question, while it is asked again.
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
        switch state {
        case .opening:
            return every(.notAnswered)
        case .closed:
            reader.cancel()
            return every(.unavailable)
        case let .open(store):
            reader.ask(question, request, of: Array(tails.keys), from: store) { [weak self] answer in
                self?.answer = answer
                self?.onAnswer()
            }
            let last = Dictionary(uniqueKeysWithValues: tails.keys.map { line in
                (line, charts.lastAnswer(to: question, of: line))
            })
            return (last, true)
        }
    }
}
