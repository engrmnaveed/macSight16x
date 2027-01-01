// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI
import SightVitals

/// Reads the store for System's charts beside the feed's rounds, so nothing the feed publishes waits for the store
/// (docs/engineering/views.md §11.4). One read is awaited at most: a second question like the one being read joins it,
/// another cancels it and takes its place, and only the newest question's answer is ever given.
///
/// **Opening and reading have a deadline** (`patience`). At the deadline the charts say which failed. A late opening
/// changes the history handle, so the next wakeup asks for a read.
/// A late read goes on. If it answers after all, that answer is given too. Until it does, the store is not
/// asked the same question again, so a store that is stuck is not given a read more every minute.
///
/// The tasks hold the store and what is asked, and neither this reader nor the feed, so a read that never returns
/// keeps nothing of a closed page alive.
@MainActor
final class SystemHistoryReader {
    /// Opening and reading history each get as long as a page waits for one part of its day.
    nonisolated static let patience = DayReads.partLimit

    /// What a read is for: the charts of one range, from one state of the history handle.
    struct Question: Sendable, Equatable {
        let range: ChartRange
        let generation: Int
    }

    /// What the store gave for each line, or why it could not when the deadline passed first.
    struct Answer: Sendable {
        let question: Question
        /// The end of what was asked for: "now" when it was.
        let end: Date
        let stored: [SystemLine: StoredHistory]
    }

    /// The question whose read is under way, its deadline passed or not.
    private var question: Question?
    private var requested: Set<SystemLine> = []

    /// Whether the deadline for opening or reading has passed.
    private(set) var isOverdue = false
    private var isOpening = false

    /// How many reads were started, excluding waits for opening, for tests and measurement.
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
        question != nil && !isOpening && !isOverdue
    }

    /// Reads the store for a question, unless its read is under way already. Another question's read is cancelled, and
    /// its answer dropped if it still comes. `onAnswer` is called on the main actor: once, or a second time when the
    /// store answers after the deadline. With no store yet, only the deadline runs, for opening.
    func ask(
        _ question: Question,
        _ request: HistoryRequest,
        of lines: [SystemLine],
        from store: (any VitalsHistoryProvider)?,
        onAnswer: @escaping @MainActor (Answer) -> Void
    ) {
        // A new line needs its own answer. A disappearing line can leave the read alone, and no change
        // of lines restarts the deadline for opening the store.
        guard question != self.question || (store != nil && !requested.isSuperset(of: lines)) else { return }
        cancel()
        self.question = question
        requested = Set(lines)
        isOpening = store == nil
        let answer = { @MainActor (stored: (SystemLine) -> StoredHistory) in
            let stored = lines.map { ($0, stored($0)) }
            let answer = Dictionary(uniqueKeysWithValues: stored)
            onAnswer(Answer(question: question, end: request.range.end, stored: answer))
        }
        if let store {
            reads += 1
            tasks.append(Task { [weak self] in
                guard !Task.isCancelled else { return }
                let read = await HistorySeries.read(request, of: lines.map(\.metric), from: store)
                guard let self, !Task.isCancelled else { return }
                cancel()
                answer { read[$0.metric] ?? .readFailed }
            })
        }
        tasks.append(Task { [weak self, wait] in
            await wait(Self.patience)
            guard let self, !Task.isCancelled else { return }
            isOverdue = true
            answer { _ in isOpening ? .unavailable : .readFailed }
        })
    }

    /// Stops waiting for the read under way, if any: its answer is dropped.
    func cancel() {
        for task in tasks {
            task.cancel()
        }
        tasks = []
        question = nil
        requested = []
        isOpening = false
        isOverdue = false
    }
}
