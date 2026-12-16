// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Synchronization

/// A process provider the test drives: it hands out a stream per subscription, sends what the test gives it on the
/// latest, ends it when told, and keeps every attention it was asked for. Every wait is on a continuation the provider
/// resumes, never on time.
final class ScriptedProcessProvider: ProcessProvider, Sendable {
    private struct State {
        var streams: [AsyncStream<ProcessEvent>.Continuation] = []
        var attentions: [Attention] = []
        var subscriptionWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
        var attentionWaiters: [(want: @Sendable (Attention) -> Bool, continuation: CheckedContinuation<Void, Never>)] =
            []
        /// An attention the provider holds the caller on, until the test lets it go.
        var holdWhen: (@Sendable (Attention) -> Bool)?
        var held: CheckedContinuation<Void, Never>?
        var heldWaiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())
    private let processCapabilities: ProcessCapabilities

    init(capabilities: ProcessCapabilities = .demo) {
        processCapabilities = capabilities
    }

    func capabilities() async -> ProcessCapabilities {
        processCapabilities
    }

    func events() -> AsyncStream<ProcessEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: ProcessEvent.self)
        let ready = state.withLock { state in
            state.streams.append(continuation)
            let count = state.streams.count
            let ready = state.subscriptionWaiters.filter { $0.count <= count }.map(\.continuation)
            state.subscriptionWaiters.removeAll { $0.count <= count }
            return ready
        }
        ready.forEach { $0.resume() }
        return stream
    }

    func setProcessAttention(_ attention: Attention) async {
        let (ready, hold) = state.withLock { state in
            state.attentions.append(attention)
            let ready = state.attentionWaiters.filter { $0.want(attention) }.map(\.continuation)
            state.attentionWaiters.removeAll { $0.want(attention) }
            return (ready, state.holdWhen?(attention) ?? false)
        }
        ready.forEach { $0.resume() }
        guard hold else { return }
        await withCheckedContinuation { continuation in
            let waiting = state.withLock { state in
                state.holdWhen = nil
                state.held = continuation
                let waiting = state.heldWaiters
                state.heldWaiters = []
                return waiting
            }
            waiting.forEach { $0.resume() }
        }
    }

    /// Holds the next caller whose attention `want` accepts, once, until `releaseAttention()`.
    func holdAttention(_ want: @escaping @Sendable (Attention) -> Bool) {
        state.withLock { $0.holdWhen = want }
    }

    /// Waits until a caller is held.
    func waitForHeldAttention() async {
        await withCheckedContinuation { continuation in
            let now = state.withLock { state in
                if state.held != nil {
                    return true
                }
                state.heldWaiters.append(continuation)
                return false
            }
            if now {
                continuation.resume()
            }
        }
    }

    /// Lets the held caller go on.
    func releaseAttention() {
        state.withLock { state in
            let held = state.held
            state.held = nil
            return held
        }?.resume()
    }

    /// Sends events on the latest stream.
    func send(_ events: [ProcessEvent]) {
        let stream = state.withLock { $0.streams.last }
        for event in events {
            stream?.yield(event)
        }
    }

    /// Ends the latest stream, as a provider that went away.
    func finish() {
        state.withLock { $0.streams.last }?.finish()
    }

    /// How many streams were handed out.
    var subscriptions: Int {
        state.withLock { $0.streams.count }
    }

    /// Every attention asked for, in order.
    var attentions: [Attention] {
        state.withLock { $0.attentions }
    }

    /// Waits until `count` streams were handed out.
    func waitForSubscriptions(_ count: Int) async {
        await withCheckedContinuation { continuation in
            let now = state.withLock { state in
                if state.streams.count >= count {
                    return true
                }
                state.subscriptionWaiters.append((count, continuation))
                return false
            }
            if now {
                continuation.resume()
            }
        }
    }

    /// Waits until the latest attention asked for is one `want` accepts.
    func waitForAttention(_ want: @escaping @Sendable (Attention) -> Bool) async {
        await withCheckedContinuation { continuation in
            let now = state.withLock { state in
                if let latest = state.attentions.last, want(latest) {
                    return true
                }
                state.attentionWaiters.append((want, continuation))
                return false
            }
            if now {
                continuation.resume()
            }
        }
    }
}

/// A clock the test moves by hand. Sleepers wake when it is moved past their deadline, and the test can wait until
/// someone sleeps on it.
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

    private typealias Waiter = CheckedContinuation<Void, Never>

    private struct State {
        var now = Instant(offset: .zero)
        var nextID = 0
        var sleepers: [Int: Sleeper] = [:]
        var cancelled: Set<Int> = []
        var sleeperWaiters: [(count: Int, continuation: Waiter)] = []
    }

    private let state = Mutex(State())

    var now: Instant {
        state.withLock { $0.now }
    }

    var minimumResolution: Duration {
        .zero
    }

    func sleep(until deadline: Instant, tolerance _: Duration?) async throws {
        let id = state.withLock { state in
            state.nextID += 1
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let (outcome, ready) = state.withLock { state -> (Result<Void, any Error>?, [Waiter]) in
                    if state.cancelled.contains(id) {
                        return (.failure(CancellationError()), [])
                    }
                    if deadline <= state.now {
                        return (.success(()), [])
                    }
                    state.sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                    let count = state.sleepers.count
                    let ready = state.sleeperWaiters.filter { $0.count <= count }.map(\.continuation)
                    state.sleeperWaiters.removeAll { $0.count <= count }
                    return (nil, ready)
                }
                ready.forEach { $0.resume() }
                if let outcome {
                    continuation.resume(with: outcome)
                }
            }
        } onCancel: {
            let sleeper = state.withLock { state in
                state.cancelled.insert(id)
                return state.sleepers.removeValue(forKey: id)
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Moves the clock on, and wakes every sleeper whose deadline it reaches.
    func advance(by duration: Duration) {
        let woken = state.withLock { state in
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

    /// Waits until at least `count` sleepers are asleep on the clock.
    func waitForSleepers(_ count: Int = 1) async {
        await withCheckedContinuation { continuation in
            let now = state.withLock { state in
                if state.sleepers.count >= count {
                    return true
                }
                state.sleeperWaiters.append((count, continuation))
                return false
            }
            if now {
                continuation.resume()
            }
        }
    }
}
