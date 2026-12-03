// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Synchronization
import Testing

/// The protocol has to fit three shapes of provider. None of these observes anything: each stands in for a
/// shape, to show that it conforms under strict concurrency and delivers events.
struct ProcessProviderTests {
    static let script: [ProcessEvent] = [
        .appeared(Sample.ownProcess),
        .gap(Sample.gap),
        .exited(Sample.ownProcess.key, ProcessExit(time: Sample.seen.addingTimeInterval(95), isExact: false)),
    ]

    @Test func `an actor that scans on a timer can be a provider`() async {
        let scanner = ScannerShaped(passes: [[Self.script[0]], Array(Self.script[1...])])
        #expect(await collect(from: scanner.events()) == Self.script)
        #expect(await scanner.capabilities() == .sampling)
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

/// Shaped like the in-process scanner: an actor that owns its state and reports what each pass found.
private actor ScannerShaped: ProcessProvider {
    private var passes: [[ProcessEvent]]

    init(passes: [[ProcessEvent]]) {
        self.passes = passes
    }

    func capabilities() -> ProcessCapabilities {
        .sampling
    }

    nonisolated func events() -> AsyncStream<ProcessEvent> {
        AsyncStream { continuation in
            let task = Task {
                while let pass = await self.nextPass() {
                    for event in pass {
                        continuation.yield(event)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func nextPass() -> [ProcessEvent]? {
        passes.isEmpty ? nil : passes.removeFirst()
    }
}

/// Shaped like a client of a system extension: a class whose callbacks arrive on a queue it does not own.
private final class EventClientShaped: ProcessProvider {
    private let continuations = Mutex<[AsyncStream<ProcessEvent>.Continuation]>([])

    func capabilities() async -> ProcessCapabilities {
        .demo
    }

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

    func events() -> AsyncStream<ProcessEvent> {
        AsyncStream { continuation in
            for event in script {
                continuation.yield(event)
            }
            continuation.finish()
        }
    }
}
