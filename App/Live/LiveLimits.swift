// SPDX-License-Identifier: Apache-2.0

/// How long the wiring waits for what it asks for (docs/engineering/architecture.md §17).
extension LiveWiring {
    /// How long a start waits for the pipeline to open its runs. The clearing before that can take minutes, and does
    /// not end while the disk is full. The vitals wait with it, and their sampler holds an hour.
    static var openingLimit: Duration {
        .seconds(600)
    }

    /// How long a start waits for the lists before it stores the vitals without them, and a change before it says that
    /// it is not in force yet. macOS is asked for a part of them, and nobody can say that it answers.
    static var listsLimit: Duration {
        .seconds(30)
    }

    /// How long the pages wait each minute for what the pipeline still has to write. The store can be busy for minutes,
    /// and they are told all the same.
    static var writingLimit: Duration {
        .seconds(5)
    }

    /// The same where Glance opens and the person looks at it.
    static var glanceLimit: Duration {
        .seconds(1)
    }
}

extension LiveParts {
    /// What a task gives, or `nil` where a moment comes first or whoever asks is cancelled. The task goes on then.
    func value<Value: Sendable>(of task: Task<Value, Never>, until moment: Duration?) async -> Value? {
        let (answers, answer) = AsyncStream<Value?>.makeStream()
        Task { await answer.yield(task.value) }
        let limited = moment.map { moment in
            Task {
                guard await (try? sleep(until: moment)) != nil else { return }
                answer.yield(nil)
            }
        }
        defer { limited?.cancel() }
        for await value in answers {
            return value
        }
        return nil
    }
}
