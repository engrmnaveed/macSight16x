// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Synchronization
import Testing

/// The protocol has to fit three shapes of provider. None of these observes anything: each stands in for a
/// shape, to show that it conforms under strict concurrency and delivers events.
struct ConnectionProviderTests {
    /// An opening with a sampled connection, a sleep after the look that last saw it, and the look that found it gone.
    static let script: [ConnectionEvent] = [
        .appeared(Sample.sampled),
        .resynchronized,
        .gap(ObservationGap(
            from: Sample.sampled.lastSeen,
            to: Sample.seen.addingTimeInterval(90),
            reason: .notRunning
        )!),
        .ended(Sample.ended(Sample.sampled, at: Sample.seen.addingTimeInterval(95), isExact: false)),
    ]

    @Test func `the script each shape plays keeps the stream contract`() {
        #expect(ConnectionStreamAudit.violations(in: Self.script, capabilities: .sampling, finished: true).isEmpty)
    }

    @Test func `an actor that looks on a timer can be a provider`() async {
        let sampler = SamplerShaped(looks: [Array(Self.script[0 ... 1]), [], Array(Self.script[2...])])
        let delivered = await collect(from: sampler.events())
        #expect(delivered == Self.script)
        // Every look delivered, so the opening must have ended.
        #expect(ConnectionStreamAudit.violations(in: delivered, capabilities: .sampling, finished: true).isEmpty)
        #expect(await sampler.capabilities().interval == .seconds(5))
        #expect(await sampler.capabilities().canEnforce == false)
    }

    @Test func `attention takes effect from the provider's next look, never in the middle of one`() async {
        let sampler = SamplerShaped(looks: [[], []])
        await sampler.setConnectionAttention(Attention(isWatched: true, focus: [Sample.process]))
        #expect(await sampler.capabilities().interval == .seconds(5))
        #expect(await sampler.look() != nil)
        #expect(await sampler.capabilities().interval == .seconds(1))
        #expect(await sampler.watched() == [Sample.process])
    }

    @Test func `a class fed by callbacks from another process can be a provider`() async throws {
        let client = FilterClientShaped(watchOnly: true)
        let stream = client.events()
        client.received(Self.script)
        client.connectionLost(at: Sample.seen.addingTimeInterval(100))

        let lost = try ConnectionEvent.gap(
            #require(ObservationGap(
                from: Sample.seen.addingTimeInterval(100),
                to: Sample.seen.addingTimeInterval(100),
                reason: .sourceFailed
            ))
        )
        #expect(await collect(from: stream) == Self.script + [lost])
        #expect(await client.capabilities() == .contentFilter(watchOnly: true))
    }

    @Test func `a value that replays fixtures can be a provider`() async {
        let fixtures = FixtureShaped(script: Self.script)
        #expect(await collect(from: fixtures.events()) == Self.script)
        #expect(await fixtures.capabilities() == .demo)
    }

    @Test func `each call to events returns a new stream`() async {
        let fixtures = FixtureShaped(script: Self.script)
        let first = fixtures.events()
        let second = fixtures.events()
        #expect(await collect(from: first) == Self.script)
        #expect(await collect(from: second) == Self.script)
    }

    @Test func `code above the seam reads any provider the same way`() async {
        let providers: [any ConnectionProvider] = [
            SamplerShaped(looks: [Self.script]),
            FixtureShaped(script: Self.script),
        ]
        var seen: [ConnectionProviderID] = []
        for provider in providers {
            await provider.setConnectionAttention(.background)
            await seen.append(provider.capabilities().provider)
            #expect(await collect(from: provider.events()) == Self.script)
        }
        #expect(seen == [.sampling, .demo])
    }

    private func collect(from stream: AsyncStream<ConnectionEvent>) async -> [ConnectionEvent] {
        var events: [ConnectionEvent] = []
        for await event in stream {
            events.append(event)
        }
        return events
    }
}

/// Shaped like the in-process sampler: an actor that owns its state and reports what each look found. Attention it
/// is given waits for the next look.
private actor SamplerShaped: ConnectionProvider {
    private var looks: [[ConnectionEvent]]
    private var asked = Attention.background
    private var attention = Attention.background

    init(looks: [[ConnectionEvent]]) {
        self.looks = looks
    }

    func capabilities() -> ProviderCapabilities {
        var capabilities = ProviderCapabilities.sampling
        capabilities.interval = attention.isWatched ? .seconds(1) : .seconds(5)
        return capabilities
    }

    func setConnectionAttention(_ attention: Attention) {
        asked = attention
    }

    /// The processes it watches for children.
    func watched() -> Set<ProcessKey> {
        attention.focus
    }

    nonisolated func events() -> AsyncStream<ConnectionEvent> {
        AsyncStream { continuation in
            let task = Task {
                while let look = await self.look() {
                    for event in look {
                        continuation.yield(event)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// One look: it starts with the attention asked for since the last one.
    func look() -> [ConnectionEvent]? {
        guard !looks.isEmpty else { return nil }
        attention = asked
        return looks.removeFirst()
    }
}

/// Shaped like the filter's client: a class whose callbacks arrive on a queue it does not own.
private final class FilterClientShaped: ConnectionProvider {
    private let continuations = Mutex<[AsyncStream<ConnectionEvent>.Continuation]>([])
    private let watchOnly: Bool

    init(watchOnly: Bool) {
        self.watchOnly = watchOnly
    }

    func capabilities() async -> ProviderCapabilities {
        .contentFilter(watchOnly: watchOnly)
    }

    func setConnectionAttention(_: Attention) async {}

    func events() -> AsyncStream<ConnectionEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: ConnectionEvent.self)
        continuations.withLock { $0.append(continuation) }
        return stream
    }

    /// What the listener calls when the other process sends events.
    func received(_ events: [ConnectionEvent]) {
        continuations.withLock { continuations in
            for continuation in continuations {
                for event in events {
                    continuation.yield(event)
                }
            }
        }
    }

    /// What the listener calls when the other process goes away. The stream reports a gap; it does not fail.
    func connectionLost(at time: Date) {
        continuations.withLock { continuations in
            for continuation in continuations {
                continuation.yield(.gap(ObservationGap(from: time, to: time, reason: .sourceFailed)!))
                continuation.finish()
            }
            continuations = []
        }
    }
}

/// Shaped like demo mode: a value that replays what it was given.
private struct FixtureShaped: ConnectionProvider {
    let script: [ConnectionEvent]

    func capabilities() async -> ProviderCapabilities {
        .demo
    }

    func setConnectionAttention(_: Attention) async {}

    func events() -> AsyncStream<ConnectionEvent> {
        AsyncStream { continuation in
            for event in script {
                continuation.yield(event)
            }
            continuation.finish()
        }
    }
}
