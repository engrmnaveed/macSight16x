// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// A process provider the test drives: it hands out a stream per subscription, sends what the test gives it on the
/// latest, ends it when told, and keeps every attention it was asked for. Every wait is for something the provider
/// did, never for time, and answers cancellation (`WatchedState`).
final class ScriptedProcessProvider: ProcessProvider, Sendable {
    private struct State {
        var streams: [AsyncStream<ProcessEvent>.Continuation] = []
        var attentions: [Attention] = []
        /// An attention the provider holds the caller on, until the test lets it go.
        var holdWhen: (@Sendable (Attention) -> Bool)?
        var isHeld = false
    }

    private let state = WatchedState(State())
    private let processCapabilities: ProcessCapabilities

    init(capabilities: ProcessCapabilities = .demo) {
        processCapabilities = capabilities
    }

    func capabilities() async -> ProcessCapabilities {
        processCapabilities
    }

    func events() -> AsyncStream<ProcessEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: ProcessEvent.self)
        state.update { $0.streams.append(continuation) }
        return stream
    }

    func setProcessAttention(_ attention: Attention) async {
        let hold = state.update { state in
            state.attentions.append(attention)
            guard state.holdWhen?(attention) == true else { return false }
            state.holdWhen = nil
            state.isHeld = true
            return true
        }
        if hold {
            await state.wait { !$0.isHeld }
        }
    }

    /// Holds the next caller whose attention `want` accepts, once, until `releaseAttention()`.
    func holdAttention(_ want: @escaping @Sendable (Attention) -> Bool) {
        state.update { $0.holdWhen = want }
    }

    /// Waits until a caller is held.
    func waitForHeldAttention() async {
        await state.wait(until: \.isHeld)
    }

    /// Lets the held caller go on.
    func releaseAttention() {
        state.update { $0.isHeld = false }
    }

    /// Sends events on the latest stream.
    func send(_ events: [ProcessEvent]) {
        let stream = state.now.streams.last
        for event in events {
            stream?.yield(event)
        }
    }

    /// Ends the latest stream, as a provider that went away.
    func finish() {
        state.now.streams.last?.finish()
    }

    /// How many streams were handed out.
    var subscriptions: Int {
        state.now.streams.count
    }

    /// Every attention asked for, in order.
    var attentions: [Attention] {
        state.now.attentions
    }

    /// How many tasks wait for something the provider does, a held caller included.
    var waiting: Int {
        state.waiting
    }

    /// Waits until `count` streams were handed out.
    func waitForSubscriptions(_ count: Int) async {
        await state.wait { $0.streams.count >= count }
    }

    /// Waits until the latest attention asked for is one `want` accepts.
    func waitForAttention(_ want: @escaping @Sendable (Attention) -> Bool) async {
        await state.wait { $0.attentions.last.map(want) ?? false }
    }
}

/// A clock the test moves by hand. Sleepers wake when it is moved past their deadline, and the test can wait until
/// someone sleeps on it. Every wait and every sleep answers cancellation.
final class ManualClock: Clock, Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration

        func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private struct Sleeper {
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = Instant(offset: .zero)
        var nextID = 0
        var sleepers: [Int: Sleeper] = [:]
    }

    private let state = WatchedState(State())

    var now: Instant {
        state.now.now
    }

    var minimumResolution: Duration {
        .zero
    }

    func sleep(until deadline: Instant, tolerance _: Duration?) async throws {
        let id = state.update { state in
            state.nextID += 1
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                // A cancellation before this finds no sleeper to wake, so it is asked for here, under the same lock.
                let outcome = state.update { state -> Result<Void, any Error>? in
                    if Task.isCancelled {
                        return .failure(CancellationError())
                    }
                    if deadline <= state.now {
                        return .success(())
                    }
                    state.sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                    return nil
                }
                if let outcome {
                    continuation.resume(with: outcome)
                }
            }
        } onCancel: {
            state.update { $0.sleepers.removeValue(forKey: id) }?.continuation
                .resume(throwing: CancellationError())
        }
    }

    /// Moves the clock on, and wakes every sleeper whose deadline it reaches.
    func advance(by duration: Duration) {
        let woken = state.update { state in
            state.now = state.now.advanced(by: duration)
            let now = state.now
            let due = state.sleepers.filter { $0.value.deadline <= now }
            for id in due.keys {
                state.sleepers[id] = nil
            }
            return due.values.map(\.continuation)
        }
        woken.forEach { $0.resume() }
    }

    /// How many sleepers are asleep on the clock.
    var sleepers: Int {
        state.now.sleepers.count
    }

    /// How many tasks wait for sleepers.
    var waiting: Int {
        state.waiting
    }

    /// Waits until at least `count` sleepers are asleep on the clock.
    func waitForSleepers(_ count: Int = 1) async {
        await state.wait { $0.sleepers.count >= count }
    }
}
