// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The session service over a provider and a clock the test drives. Every wait is on something the service, the
/// provider or the clock does, never on time, and ends when the test's task is cancelled, as its time limit does.
@Suite("Session service", .hangCeiling)
struct SessionServiceTests {
    typealias Service = SessionService<AgentMatcher>
    static let timing = SessionServiceTiming()

    /// A service, its provider and its clock, and the world the provider reports.
    struct Harness {
        let provider = ScriptedProcessProvider()
        let clock = ManualClock()
        var world = EngineWorld()
        var sent = 0
        var service: Service

        /// `wallTime` is what the service's wall clock says when it is asked: only when it forgets everything.
        init(
            bufferLimit: Int = ProviderStream.bufferLimit,
            recognizer: AgentMatcher = EngineRegistry.matcher(),
            began: Date = EngineWorld.began,
            projectIDs: CountingProjectIDs = CountingProjectIDs(),
            wallTime: Date = EngineWorld.began
        ) async {
            service = await Service.start(
                provider: provider,
                recognizer: recognizer,
                began: began,
                home: ProjectFixture.rule,
                bufferLimit: bufferLimit,
                projectIDs: projectIDs,
                limits: SessionEngineLimits(),
                clock: clock,
                timing: SessionServiceTests.timing,
                wallTime: { wallTime }
            )
            await provider.waitForSubscriptions(1)
        }

        /// Sends what the world did since the last send, and waits until the service has taken it.
        mutating func send(_ extra: [ProcessEvent] = []) async {
            let events = Array(world.events[sent...]) + extra
            sent = world.events.count
            let before = await service.eventsTaken
            provider.send(events)
            await service.waitUntilTaken(before + events.count)
        }

        /// Lets the stream go quiet: once the service is back at the stream, the clock passes the quiet time, and the
        /// service settles. A quiet time that passed before it was back would start over.
        func goQuiet() async {
            await provider.waitUntilAsked()
            let settled = await service.quietSettles
            await clock.waitForSleepers(1)
            clock.advance(by: SessionServiceTests.timing.quietAfter)
            await service.waitUntilQuietSettles(settled + 1)
        }

        /// Makes a call that sends attention, in a task of its own: it returns once the latest attention is sent, which
        /// it does not give up when cancelled, so were that never to come, the test would not end either.
        func call(_ work: @escaping @Sendable (Service) async -> Void) async {
            let called = Task { [service] in await work(service) }
            #expect(await value(of: called) != nil)
        }
    }

    /// A reader of the service: its stream, its number (readers are numbered in the order they first ask), and the
    /// audit
    /// of what it was given.
    struct Reader {
        var iterator: AsyncStream<SessionEvent>.Iterator
        let id: UInt64
        let service: Service
        var audit = SessionStreamAudit()

        init(_ service: Service, number: UInt64) {
            iterator = service.events().makeAsyncIterator()
            id = number
            self.service = service
        }

        /// Takes `count` events, each one the service already holds for it: an event that is not there is recorded as
        /// an issue, never waited for, so a test that breaks fails rather than waits.
        mutating func take(_ count: Int) async -> [SessionEvent] {
            var events: [SessionEvent] = []
            while events.count < count {
                // Before it first asks, a reader has its opening at once.
                let known = await service.state.isSubscribed(id)
                if known, await !service.state.hasEvent(for: id) {
                    Issue.record("Reader \(id) has no event to take after \(events.count) of \(count).")
                    break
                }
                guard let event = await iterator.next() else { break }
                audit.check(event)
                events.append(event)
            }
            return events
        }
    }

    @Test func `it reads the provider's stream, and publishes a moment once the stream goes quiet`() async {
        var harness = await Harness()
        var reader = Reader(harness.service, number: 0)
        #expect(await reader.take(1) == [.resynchronized])
        let root = harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        // The opening's marker resolves it whole.
        #expect(await SeamDriver.shape(reader.take(1)) == ["opened 700"])

        harness.world.tick()
        harness.world.start(701, .curl, parent: root)
        await harness.send()
        // The moment is not over until the next one, or until the stream goes quiet.
        #expect(await harness.service.snapshot().sessions.first?.counts.membersRunning == 0)
        await harness.goQuiet()
        #expect(await SeamDriver.shape(reader.take(1)) == ["changed 700"])
        #expect(await harness.service.snapshot().sessions.first?.counts.membersRunning == 1)
        #expect(await harness.service.snapshot().counts.eventsAfterSettle == 0)
        #expect(reader.audit.violations.isEmpty)
        await harness.service.stop()
    }

    @Test func `two readers at once get the same events, and a late one gets no history`() async {
        var harness = await Harness()
        var first = Reader(harness.service, number: 0)
        var second = Reader(harness.service, number: 1)
        _ = await first.take(1)
        _ = await second.take(1)
        let root = harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        harness.world.tick()
        harness.world.start(701, .curl, parent: root)
        await harness.send()
        await harness.goQuiet()
        let one = await first.take(2)
        let two = await second.take(2)
        #expect(one == two)
        #expect(SeamDriver.shape(one) == ["opened 700", "changed 700"])

        var late = Reader(harness.service, number: 2)
        let opening = await late.take(2)
        #expect(SeamDriver.shape(opening) == ["opened 700", "marker"])
        #expect(opening.first?.session == one.last?.session)
        #expect(first.audit.violations.isEmpty && second.audit.violations.isEmpty && late.audit.violations.isEmpty)
        #expect(await harness.service.readerCount == 3)
        await harness.service.stop()
    }

    @Test func `a reader whose task is cancelled is let go at once`() async {
        let harness = await Harness()
        let service = harness.service
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let task = Task {
            for await _ in service.events() {
                signal.yield()
            }
        }
        var waiting = started.makeAsyncIterator()
        _ = await waiting.next()
        #expect(await service.readerCount == 1)
        task.cancel()
        #expect(await value(of: task) != nil)
        #expect(await service.readerCount == 0)
        await service.stop()
    }

    @Test func `a reader that stops reading falls behind at its limit, costs nothing more, and others go on`() async {
        var harness = await Harness(bufferLimit: 4)
        var stopped = Reader(harness.service, number: 0)
        var going = Reader(harness.service, number: 1)
        _ = await stopped.take(1)
        _ = await going.take(1)
        let root = harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        for pid: Int32 in 701 ... 710 {
            harness.world.tick()
            harness.world.start(pid, .curl, parent: root)
            await harness.send()
            await harness.goQuiet()
            _ = await going.take(1)
        }
        // The one that goes on is one event behind: the last change.
        _ = await going.take(1)
        let buffer = await harness.service.state.buffer(of: 0)
        #expect(buffer?.isBehind == true)
        #expect(buffer?.pendingCount == 0)
        let caughtUp = await stopped.take(3)
        #expect(SeamDriver.shape(caughtUp) == ["gap subscriberFellBehind", "opened 700", "marker"])
        #expect(stopped.audit.goingOn == going.audit.goingOn)
        #expect(stopped.audit.violations.isEmpty && going.audit.violations.isEmpty)
        await harness.service.stop()
    }

    @Test func `when the provider's stream ends, it subscribes again and reads the new opening as a resync`() async {
        var harness = await Harness()
        var reader = Reader(harness.service, number: 0)
        _ = await reader.take(1)
        let left = harness.world.start(700, .agent)
        let stays = harness.world.start(710, .agent)
        await harness.send([.resynchronized])
        _ = await reader.take(2)
        // Quiet first, so that the only sleeper on the clock is the one that waits to subscribe again.
        await harness.goQuiet()
        let told = harness.world.time
        harness.provider.finish()
        await harness.clock.waitForSleepers(1)
        // Readers are told at once, before the wait to subscribe again.
        #expect(await reader.take(1) == [.notObserving(since: told)])
        #expect(await harness.service.snapshot().notObservedSince == told)
        harness.clock.advance(by: Self.timing.resubscribeAfter)
        await harness.provider.waitForSubscriptions(2)

        harness.world.tick(10)
        var record = harness.world.records[stays]
        record?.lastSeen = harness.world.time
        let before = await harness.service.eventsTaken
        harness.provider.send([record.map(ProcessEvent.appeared), .resynchronized].compactMap(\.self))
        await harness.service.waitUntilTaken(before + 2)
        // A provider with exact times: the engine reads the opening at the new stream's first event after the marker.
        #expect(await harness.service.state.isInRun)
        harness.world.tick()
        harness.world.start(720, .shell)
        harness.sent = harness.world.events.count - 1
        await harness.send()
        let events = await reader.take(3)
        #expect(SeamDriver.shape(events) == ["gap sourceFailed", "ended 700", "changed 710"])
        #expect(events.dropFirst().first?.session?.root == engineRoot(left))
        #expect(events.dropFirst().first?.session?.end?.isInsideGap == true)
        #expect(await harness.service.snapshot().notObservedSince == nil)
        #expect(await harness.service.snapshot().counts.resubscriptions == 1)
        #expect(reader.audit.violations.isEmpty)
        await harness.service.stop()
    }

    @Test func `attention: the agent processes of live sessions, with whether a screen watches, cleared at the end`()
        async
    {
        var harness = await Harness()
        let root = harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        await harness.provider.waitForAttention { $0 == Attention(isWatched: false, focus: [root]) }
        await harness.call { await $0.setWatched(true) }
        await harness.provider.waitForAttention { $0 == Attention(isWatched: true, focus: [root]) }
        harness.world.tick()
        harness.world.exit(root)
        await harness.send()
        await harness.goQuiet()
        await harness.provider.waitForAttention { $0 == Attention(isWatched: true, focus: []) }
        // Sent only when it changes, in order: first what it asks before any session, nothing in particular.
        let sent = harness.provider.attentions
        #expect(sent == [
            .background,
            Attention(isWatched: false, focus: [root]),
            Attention(isWatched: true, focus: [root]),
            Attention(isWatched: true, focus: []),
        ])
        await harness.service.stop()
    }

    @Test func `a change of registry file on a quiet stream applies once the quiet time has passed`() async {
        var harness = await Harness(recognizer: EngineRegistry.matcher(sequence: 1, other: false))
        let other = harness.world.start(710, .otherAgent)
        await harness.send([.resynchronized])
        await harness.goQuiet()
        #expect(await harness.service.snapshot().sessions.isEmpty)
        await harness.call { await $0.replaceRecognizer(EngineRegistry.matcher(sequence: 2, other: true)) }
        // The moment was settled, so the change waits for the next moment, or for the stream to stay quiet.
        #expect(await harness.service.snapshot().sessions.isEmpty)
        await harness.goQuiet()
        #expect(await harness.service.snapshot().sessions.map(\.root) == [engineRoot(other, EngineRegistry.otherAgent)])
        await harness.service.stop()
    }

    @Test func `stopping ends every reader's stream`() async {
        let harness = await Harness()
        let service = harness.service
        let task = Task {
            var count = 0
            for await _ in service.events() {
                count += 1
            }
            return count
        }
        // The reader has its opening's marker and waits for more: what ends its stream is the stop.
        await service.waitUntilReaderWaits(1)
        await service.stop()
        let taken = await value(of: task)
        #expect(taken == 1, "\(String(describing: taken)) events, or the stream never ended")
    }

    @Test func `a provider that reports every start exactly makes starts exact; one that looks does not`() {
        #expect(Service.startsAreExact(.demo))
        var looking = ProcessCapabilities.demo
        looking.interval = .seconds(5)
        #expect(!Service.startsAreExact(looking))
    }
}

/// A Mac on which no agent runs.
extension SessionServiceTests {
    @Test func `a service that finds no agent says how far it looked`() async {
        var harness = await Harness()
        #expect(await harness.service.snapshot().observedThrough == nil)
        harness.world.start(800, .shell)
        await harness.send([.resynchronized])
        await harness.goQuiet()
        let snapshot = await harness.service.snapshot()
        #expect(snapshot.observedThrough == harness.world.time)
        #expect(snapshot.sessions.isEmpty && snapshot.latest == nil && snapshot.notObservedSince == nil)
        await harness.service.stop()
    }

    @Test func `it says that the first pass is over once the stream went quiet after it was told`() async {
        var harness = await Harness()
        harness.world.start(800, .shell)
        await harness.send([.resynchronized])
        await harness.goQuiet()
        #expect(await !harness.service.snapshot().firstPassEnded)
        harness.world.tick()
        await harness.send([.firstPassEnded(harness.world.time)])
        #expect(await !harness.service.snapshot().firstPassEnded)
        await harness.goQuiet()
        let snapshot = await harness.service.snapshot()
        #expect(snapshot.firstPassEnded && snapshot.sessions.isEmpty)
        #expect(snapshot.observedThrough == harness.world.time)
        await harness.service.stop()
    }
}
