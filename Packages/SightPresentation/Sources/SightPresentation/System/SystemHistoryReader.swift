// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI
import SightVitals

/// Reads the store for System's charts beside the feed's rounds, so nothing the feed publishes waits for the store
/// (docs/engineering/views.md §11.4). One read is awaited at most: a second question like the one being read joins it,
/// another cancels it and takes its place, and only the newest question's answer is ever given.
///
/// **A read has a deadline** (`patience`). When it passes, every line is answered as a failed read, so the charts can
/// say so. The read itself goes on: if it answers after all, that answer is given too. Until it does, the store is not
/// asked the same question again, so a store that is stuck is not given a read more every minute.
///
/// The tasks hold the store and what is asked, and neither this reader nor the feed, so a read that never returns
/// keeps nothing of a closed page alive.
@MainActor
final class SystemHistoryReader {
    /// How long an answer is awaited. A read of one series took under 3 ms when measured (docs/engineering/store.md
    /// §10), so one that takes this long is a store in trouble, and not a slow one.
    nonisolated static let patience: Duration = .seconds(5)

    /// What a read is for: the charts of one range, from one state of the history handle.
    struct Question: Sendable, Equatable {
        let range: ChartRange
        let generation: Int
    }

    /// What the store gave for each line asked about, or a failed read for each when the deadline passed first.
    struct Answer: Sendable {
        let question: Question
        /// The end of what was asked for: "now" when it was.
        let end: Date
        let stored: [SystemLine: StoredHistory]
    }

    /// The question whose read is under way, its deadline passed or not.
    private var question: Question?

    /// Whether the deadline of the read under way has passed.
    private var isOverdue = false

    /// How many reads were started: for tests and measurement, and to tell a replaced read's answer from the newest.
    private(set) var reads = 0

    /// The read under way and its deadline, which a test waits for.
    private(set) var tasks: [Task<Void, Never>] = []

    /// Waits for as long as an answer is awaited. A test ends the wait itself, so none depends on a clock. The Mac's
    /// sleep does not count: a read cut in two by it is not overdue when the Mac wakes.
    var wait: @Sendable (Duration) async -> Void = { patience in
        try? await Task.sleep(for: patience, clock: .suspending)
    }

    /// Whether an answer is awaited: a read is under way, and its deadline has not passed.
    var isAwaiting: Bool {
        question != nil && !isOverdue
    }

    /// Reads the store for a question, unless its read is under way already. Another question's read is cancelled, and
    /// its answer dropped if it still comes. `onAnswer` is called on the main actor: once, or a second time when the
    /// store answers after the deadline.
    func ask(
        _ question: Question,
        _ request: HistoryRequest,
        of lines: [SystemLine],
        from store: any VitalsHistoryProvider,
        onAnswer: @escaping @MainActor (Answer) -> Void
    ) {
        guard question != self.question else { return }
        cancel()
        self.question = question
        reads += 1
        let number = reads
        let answer = { @MainActor (stored: (SystemLine) -> StoredHistory) in
            let stored = lines.map { ($0, stored($0)) }
            let answer = Dictionary(uniqueKeysWithValues: stored)
            onAnswer(Answer(question: question, end: request.range.end, stored: answer))
        }
        let read = Task { [weak self] in
            let read = await HistorySeries.read(request, of: lines.map(\.metric), from: store)
            guard let self, isUnderWay(number) else { return }
            cancel()
            answer { read[$0.metric] ?? .readFailed }
        }
        let deadline = Task { [weak self, wait] in
            await wait(Self.patience)
            guard let self, isUnderWay(number) else { return }
            isOverdue = true
            answer { _ in .readFailed }
        }
        tasks = [read, deadline]
    }

    /// Stops waiting for the read under way, if any: its answer is dropped.
    func cancel() {
        for task in tasks {
            task.cancel()
        }
        tasks = []
        question = nil
        isOverdue = false
    }

    /// Whether a read is still the one under way: not answered, not cancelled and not replaced.
    private func isUnderWay(_ number: Int) -> Bool {
        question != nil && number == reads
    }
}
