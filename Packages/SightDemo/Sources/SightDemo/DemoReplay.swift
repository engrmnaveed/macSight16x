// SPDX-License-Identifier: Apache-2.0

import Foundation

/// An event of the sample day and the demo time it happens at.
struct Timed<Event: Sendable>: Sendable {
    let time: Date
    let event: Event
}

extension Timed: Equatable where Event: Equatable {}

/// Plays the sample day to one consumer, the way a provider reports what it sees.
enum DemoReplay {
    /// A stream that reports `opening` at once, then each of `changes` once `clock` reaches its time.
    ///
    /// `changes` must be in time order and later than the clock's time when the stream was made. After the
    /// last change the stream stays open, as a provider's does, until the demo ends or the consumer stops.
    static func stream<Event: Sendable>(
        opening: [Event],
        changes: [Timed<Event>],
        clock: DemoClock
    ) -> AsyncStream<Event> {
        AsyncStream { continuation in
            for event in opening {
                continuation.yield(event)
            }
            let task = Task {
                for change in changes {
                    guard await clock.wait(until: change.time) else {
                        continuation.finish()
                        return
                    }
                    continuation.yield(change.event)
                }
                _ = await clock.wait(until: .distantFuture)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Sorts changes by time, keeping the given order for changes at the same time.
    static func inTimeOrder<Event: Sendable>(_ changes: [Timed<Event>]) -> [Timed<Event>] {
        changes.enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map(\.element)
    }
}
