// SPDX-License-Identifier: Apache-2.0

import SightUI
import SightVitals

/// Reads the store for System's charts beside the feed's rounds, so nothing the feed publishes waits for the store
/// (docs/engineering/views.md §11.4). One read is awaited at most: a second question like the one being read joins it,
/// another cancels it and takes its place, and only the newest question's answer is ever given.
///
/// The read's own task holds the store and what is asked, and neither this reader nor the feed.
@MainActor
final class SystemHistoryReader {
    /// What a read is for: the charts of one range, from one state of the history handle.
    struct Question: Sendable, Equatable {
        let range: ChartRange
        let generation: Int
    }

    /// What the store gave for each line asked about.
    struct Answer: Sendable {
        let question: Question
        let stored: [SystemLine: StoredHistory]
    }

    /// The question under way, or `nil` when no answer is awaited.
    private(set) var question: Question?

    /// How many reads were started: for tests and measurement, and to tell a replaced read's answer from the newest.
    private(set) var reads = 0

    private var task: Task<Void, Never>?

    /// Reads the store for a question, unless its read is under way already. Another question's read is cancelled, and
    /// its answer dropped if it still comes. `onAnswer` is called on the main actor, once.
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
        task = Task { [weak self] in
            let read = await HistorySeries.read(request, of: lines.map(\.metric), from: store)
            guard let self, number == reads, self.question != nil else { return }
            self.question = nil
            task = nil
            let stored = lines.map { ($0, read[$0.metric] ?? .readFailed) }
            onAnswer(Answer(question: question, stored: Dictionary(uniqueKeysWithValues: stored)))
        }
    }

    /// Stops waiting for the read under way, if any: its answer is dropped.
    func cancel() {
        task?.cancel()
        task = nil
        question = nil
    }
}
