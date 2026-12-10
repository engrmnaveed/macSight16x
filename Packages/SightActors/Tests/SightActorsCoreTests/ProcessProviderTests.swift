// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Synchronization
import Testing

/// The protocol has to fit three shapes of provider. None of these observes anything: each stands in for a
/// shape, to show that it conforms under strict concurrency and delivers events.
struct ProcessProviderTests {
    /// An opening with the person's process, a sleep after the pass that last saw it, and the pass that found it gone.
    static let script: [ProcessEvent] = [
        .appeared(Sample.ownProcess),
        .resynchronized,
        .gap(ObservationGap(
            from: Sample.ownProcess.lastSeen,
            to: Sample.seen.addingTimeInterval(90),
            reason: .notRunning
        )!),
        .exited(Sample.exited(Sample.ownProcess, at: Sample.seen.addingTimeInterval(95), isExact: false)),
    ]

    @Test func `the script each shape plays keeps the stream contract`() {
        let found = ProcessStreamAudit.violations(
            in: Self.script,
            capabilities: .sampling,
            personUserID: 501,
            finished: true
        )
        #expect(found.isEmpty)
    }

    @Test func `an actor that scans on a timer can be a provider`() async {
        let scanner = ScannerShaped(passes: [Array(Self.script[0 ... 1]), Array(Self.script[2...])])
        let delivered = await collect(from: scanner.events())
        #expect(delivered == Self.script)
        // Every pass delivered, so the opening must have ended.
        let found = ProcessStreamAudit.violations(
            in: delivered,
            capabilities: .sampling,
            personUserID: 501,
            finished: true
        )
        #expect(found.isEmpty)
        #expect(await scanner.capabilities() == .sampling)
    }

    @Test func `attention takes effect from the scanner's next pass, never in the middle of one`() async {
        let scanner = ScannerShaped(passes: [[], []])
        await scanner.setProcessAttention(Attention(isWatched: true, focus: [Sample.ownProcess.key]))
        #expect(await scanner.capabilities().interval == .seconds(5))
        #expect(await scanner.watched().isEmpty)
        #expect(await scanner.pass() != nil)
        #expect(await scanner.capabilities().interval == .seconds(1))
        #expect(await scanner.watched() == [Sample.ownProcess.key])
    }

    @Test func `code above the seam tells any provider what matters most the same way`() async {
        let scanner = ScannerShaped(passes: [[]])
        let providers: [any ProcessProvider] = [scanner, EventClientShaped(), FixtureShaped(script: Self.script)]
        for provider in providers {
            await provider.setProcessAttention(.background)
            await provider.setProcessAttention(Attention(isWatched: false, focus: [Sample.parent]))
        }
        #expect(await scanner.pass() != nil)
        #expect(await scanner.watched() == [Sample.parent])
        #expect(await scanner.capabilities().interval == .seconds(5))
    }

    @Test func `a class fed by callbacks from another process can be a provider`() async {
        let client = EventClientShaped()
        let stream = client.events()
        client.received(Self.script)
        client.finished()
        #expect(await collect(from: stream) == Self.script)
        #expect(await client.capabilities() == .demo)
    }

    @Test func `a value that replays fixtures can be a provider, and each call returns a new stream`() async {
        let fixtures: any ProcessProvider = FixtureShaped(script: Self.script)
        #expect(await collect(from: fixtures.events()) == Self.script)
        #expect(await collect(from: fixtures.events()) == Self.script)
        #expect(await fixtures.capabilities() == .demo)
    }

    private func collect(from stream: AsyncStream<ProcessEvent>) async -> [ProcessEvent] {
        var events: [ProcessEvent] = []
        for await event in stream {
            events.append(event)
        }
        return events
    }
}

/// Shaped like the in-process scanner: an actor that owns its state and reports what each pass found. Attention it
/// is given waits for the next pass.
private actor ScannerShaped: ProcessProvider {
    private var passes: [[ProcessEvent]]
    private var asked = Attention.background
    private var attention = Attention.background

    init(passes: [[ProcessEvent]]) {
        self.passes = passes
    }

    func capabilities() -> ProcessCapabilities {
        var capabilities = ProcessCapabilities.sampling
        capabilities.interval = attention.isWatched ? .seconds(1) : .seconds(5)
        return capabilities
    }

    func setProcessAttention(_ attention: Attention) {
        asked = attention
    }

    /// The processes it watches for children.
    func watched() -> Set<ProcessKey> {
        attention.focus
    }

    nonisolated func events() -> AsyncStream<ProcessEvent> {
        AsyncStream { continuation in
            let task = Task {
                while let pass = await self.pass() {
                    for event in pass {
                        continuation.yield(event)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// One pass: it starts with the attention asked for since the last one.
    func pass() -> [ProcessEvent]? {
        guard !passes.isEmpty else { return nil }
        attention = asked
        return passes.removeFirst()
    }
}

/// Shaped like a client of a system extension: a class whose callbacks arrive on a queue it does not own.
private final class EventClientShaped: ProcessProvider {
    private let continuations = Mutex<[AsyncStream<ProcessEvent>.Continuation]>([])

    func capabilities() async -> ProcessCapabilities {
        .demo
    }

    func setProcessAttention(_: Attention) async {}

    func events() -> AsyncStream<ProcessEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: ProcessEvent.self)
        continuations.withLock { $0.append(continuation) }
        return stream
    }

    func received(_ events: [ProcessEvent]) {
        continuations.withLock { continuations in
            for continuation in continuations {
                for event in events {
                    continuation.yield(event)
                }
            }
        }
    }

    func finished() {
        continuations.withLock { continuations in
            for continuation in continuations {
                continuation.finish()
            }
            continuations = []
        }
    }
}

/// Shaped like demo mode: a value that replays what it was given.
private struct FixtureShaped: ProcessProvider {
    let script: [ProcessEvent]

    func capabilities() async -> ProcessCapabilities {
        .demo
    }

    func setProcessAttention(_: Attention) async {}

    func events() -> AsyncStream<ProcessEvent> {
        AsyncStream { continuation in
            for event in script {
                continuation.yield(event)
            }
            continuation.finish()
        }
    }
}
