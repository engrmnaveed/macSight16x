// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// A process provider the test drives: it hands out a stream per subscription, sends what the test gives it on the
/// latest, ends it when told, and keeps every attention it was asked for. It gives a stream's events as the service
/// asks for them, one each time, so it knows when the service waits at the stream. Every wait is for something the
/// provider was asked or did, never for time, and answers cancellation (`WatchedState`), but for a caller held though
/// it is cancelled (`holdAttention(thoughCancelled:_:)`).
final class ScriptedProcessProvider: ProcessProvider, Sendable {
    /// One subscription's stream.
    private struct Stream {
        /// The events sent and not yet taken.
        var events: [ProcessEvent] = []
        var isFinished = false
        /// Whether the service asks for the next event, and has not been given it.
        var isAsked = false

        /// Whether the next ask is answered at once.
        var hasAnswer: Bool {
            !events.isEmpty || isFinished
        }
    }

    private struct State {
        var streams: [Stream] = []
        var attentions: [Attention] = []
        /// An attention the provider holds the caller on, until the test lets it go.
        var holdWhen: (@Sendable (Attention) -> Bool)?
        /// Whether that caller stays held when its task is cancelled.
        var holdsThoughCancelled = false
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
        let index = state.update { state in
            state.streams.append(Stream())
            return state.streams.count - 1
        }
        return AsyncStream { await self.nextEvent(on: index) }
    }

    /// The next event of a stream, once there is one; `nil` when none is left and the stream has ended, or the asking
    /// task is cancelled.
    private func nextEvent(on index: Int) async -> ProcessEvent? {
        state.update { $0.streams[index].isAsked = true }
        await state.wait { $0.streams[index].hasAnswer }
        return state.update { state in
            state.streams[index].isAsked = false
            return state.streams[index].events.isEmpty ? nil : state.streams[index].events.removeFirst()
        }
    }

    func setProcessAttention(_ attention: Attention) async {
        let (hold, thoughCancelled) = state.update { state in
            state.attentions.append(attention)
            guard state.holdWhen?(attention) == true else { return (false, false) }
            state.holdWhen = nil
            state.isHeld = true
            return (true, state.holdsThoughCancelled)
        }
        guard hold else { return }
        if thoughCancelled {
            // A task of its own, which the caller's cancellation does not reach.
            await Task { [state] in await state.wait { !$0.isHeld } }.value
        } else {
            await state.wait { !$0.isHeld }
        }
    }

    /// Holds the next caller whose attention `want` accepts, once, until `releaseAttention()`.
    ///
    /// With `thoughCancelled` it is held also when its task is cancelled, as a provider busy with a look holds it: for
    /// a call that the service's own reading makes, never one that the test waits for.
    func holdAttention(thoughCancelled: Bool = false, _ want: @escaping @Sendable (Attention) -> Bool) {
        state.update { state in
            state.holdWhen = want
            state.holdsThoughCancelled = thoughCancelled
        }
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
        state.update { state in
            guard let latest = state.streams.indices.last else { return }
            state.streams[latest].events += events
        }
    }

    /// Ends the latest stream, as a provider that went away.
    func finish() {
        state.update { state in
            guard let latest = state.streams.indices.last else { return }
            state.streams[latest].isFinished = true
        }
    }

    /// Waits until the service waits at the latest stream: it asks for an event, and none sent is left to give it.
    func waitUntilAsked() async {
        await state.wait { state in
            state.streams.last.map { $0.isAsked && !$0.hasAnswer } ?? false
        }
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
