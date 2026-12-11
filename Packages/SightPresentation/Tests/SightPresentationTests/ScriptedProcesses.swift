// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// A per-process provider whose snapshots a test writes, and which keeps what it is told.
actor ScriptedProcesses: ProcessUsageProvider {
    private var newest: ProcessSnapshot?
    private var streams: [Int: AsyncStream<ProcessSnapshot>.Continuation] = [:]
    private var nextStream = 0
    private var emptyWaiters: [AsyncStream<Void>.Continuation] = []
    private var subscriptionWaiters: [(count: Int, waiter: AsyncStream<Void>.Continuation)] = []

    /// Every `setWatched` the provider was given, in order.
    private(set) var watched: [Bool] = []

    /// How many subscribers are listening now.
    var subscribers: Int {
        streams.count
    }

    /// Returns once nobody is listening, or the waiting task is cancelled.
    func waitUntilNoSubscribers() async {
        guard !streams.isEmpty else { return }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        emptyWaiters.append(continuation)
        for await _ in stream {}
    }

    /// Returns once `count` subscriptions have been made in all, listening or not, or the waiting task is cancelled.
    func waitForSubscriptions(_ count: Int) async {
        guard nextStream < count else { return }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        subscriptionWaiters.append((count, continuation))
        for await _ in stream {}
    }

    /// Makes a provider with no snapshot yet.
    init() {}

    /// Publishes a snapshot to every subscriber, as a pass would.
    func publish(_ snapshot: ProcessSnapshot) {
        newest = snapshot
        for stream in streams.values {
            stream.yield(snapshot)
        }
    }

    func latest() -> ProcessSnapshot? {
        newest
    }

    func updates() -> AsyncStream<ProcessSnapshot> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: ProcessSnapshot.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let key = nextStream
        nextStream += 1
        streams[key] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.drop(key) }
        }
        if let newest {
            continuation.yield(newest)
        }
        let ready = subscriptionWaiters.filter { $0.count <= nextStream }
        subscriptionWaiters.removeAll { $0.count <= nextStream }
        for entry in ready {
            entry.waiter.finish()
        }
        return stream
    }

    func setWatched(_ isWatched: Bool) {
        watched.append(isWatched)
    }

    private func drop(_ key: Int) {
        streams[key] = nil
        guard streams.isEmpty else { return }
        let waiting = emptyWaiters
        emptyWaiters = []
        for waiter in waiting {
            waiter.finish()
        }
    }
}
