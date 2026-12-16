// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The session service over a provider and a clock the test drives. Every wait is on something the service, the
/// provider or the clock does, never on time.
@Suite("Session service")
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

        init(bufferLimit: Int = ProviderStream.bufferLimit, recognizer: AgentMatcher = EngineRegistry.matcher()) async {
            service = await Service.start(
                provider: provider,
                recognizer: recognizer,
                began: EngineWorld.began,
                home: ProjectFixture.rule,
                projectIDs: CountingProjectIDs(),
                limits: SessionEngineLimits(),
                clock: clock,
                timing: SessionServiceTests.timing,
                bufferLimit: bufferLimit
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

        /// Lets the stream go quiet: the clock passes the quiet time, and the service settles.
        func goQuiet() async {
            let settled = await service.quietSettles
            await clock.waitForSleepers(1)
            clock.advance(by: SessionServiceTests.timing.quietAfter)
            await service.waitUntilQuietSettles(settled + 1)
        }
    }

    /// Takes `count` events from a reader, audited.
    static func take(_ count: Int, from iterator: inout AsyncStream<SessionEvent>.Iterator,
                     audit: inout SessionStreamAudit) async -> [SessionEvent]
    {
        var events: [SessionEvent] = []
        while events.count < count, let event = await iterator.next() {
            audit.check(event)
            events.append(event)
        }
        return events
    }

    @Test func `it reads the provider's stream, and publishes a moment once the stream goes quiet`() async {
        var harness = await Harness()
        var reader = harness.service.events().makeAsyncIterator()
        var audit = SessionStreamAudit()
        #expect(await Self.take(1, from: &reader, audit: &audit) == [.resynchronized])
        let root = harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        // The opening's marker resolves it whole.
        #expect(SeamDriver.shape(await Self.take(1, from: &reader, audit: &audit)) == ["opened 700"])

        harness.world.tick()
        harness.world.start(701, .curl, parent: root)
        await harness.send()
        // The moment is not over until the next one, or until the stream goes quiet.
        #expect(await harness.service.snapshot().sessions.first?.counts.membersRunning == 0)
        await harness.goQuiet()
        #expect(SeamDriver.shape(await Self.take(1, from: &reader, audit: &audit)) == ["changed 700"])
        #expect(await harness.service.snapshot().sessions.first?.counts.membersRunning == 1)
        #expect(await harness.service.snapshot().counts.eventsAfterSettle == 0)
        #expect(audit.violations.isEmpty)
        await harness.service.stop()
    }

    @Test func `two readers at once get the same events, and a late one gets no history`() async {
        var harness = await Harness()
        var first = harness.service.events().makeAsyncIterator()
        var second = harness.service.events().makeAsyncIterator()
        var firstAudit = SessionStreamAudit()
        var secondAudit = SessionStreamAudit()
        _ = await Self.take(1, from: &first, audit: &firstAudit)
        _ = await Self.take(1, from: &second, audit: &secondAudit)
        let root = harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        harness.world.tick()
        harness.world.start(701, .curl, parent: root)
        await harness.send()
        await harness.goQuiet()
        let one = await Self.take(2, from: &first, audit: &firstAudit)
        let two = await Self.take(2, from: &second, audit: &secondAudit)
        #expect(one == two)
        #expect(SeamDriver.shape(one) == ["opened 700", "changed 700"])

        var late = harness.service.events().makeAsyncIterator()
        var lateAudit = SessionStreamAudit()
        let opening = await Self.take(2, from: &late, audit: &lateAudit)
        #expect(SeamDriver.shape(opening) == ["opened 700", "marker"])
        #expect(opening.first?.session == one.last?.session)
        #expect(firstAudit.violations.isEmpty && secondAudit.violations.isEmpty && lateAudit.violations.isEmpty)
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
        await task.value
        #expect(await service.readerCount == 0)
        await service.stop()
    }

    @Test func `a reader that stops reading falls behind at its limit, costs nothing more, and others go on`() async {
        var harness = await Harness(bufferLimit: 4)
        var stopped = harness.service.events().makeAsyncIterator()
        var going = harness.service.events().makeAsyncIterator()
        var stoppedAudit = SessionStreamAudit()
        var goingAudit = SessionStreamAudit()
        _ = await Self.take(1, from: &stopped, audit: &stoppedAudit)
        _ = await Self.take(1, from: &going, audit: &goingAudit)
        let root = harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        for pid: Int32 in 701 ... 710 {
            harness.world.tick()
            harness.world.start(pid, .curl, parent: root)
            await harness.send()
            await harness.goQuiet()
            _ = await Self.take(1, from: &going, audit: &goingAudit)
        }
        // The one that goes on is one event behind: the last change.
        _ = await Self.take(1, from: &going, audit: &goingAudit)
        let buffer = await harness.service.state.buffer(of: 0)
        #expect(buffer?.isBehind == true)
        #expect(buffer?.pendingCount == 0)
        let caughtUp = await Self.take(3, from: &stopped, audit: &stoppedAudit)
        #expect(SeamDriver.shape(caughtUp) == ["gap subscriberFellBehind", "opened 700", "marker"])
        #expect(stoppedAudit.goingOn == goingAudit.goingOn)
        #expect(stoppedAudit.violations.isEmpty && goingAudit.violations.isEmpty)
        await harness.service.stop()
    }

    @Test func `when the provider's stream ends, it subscribes again and reads the new opening as a resync`() async {
        var harness = await Harness()
        var reader = harness.service.events().makeAsyncIterator()
        var audit = SessionStreamAudit()
        _ = await Self.take(1, from: &reader, audit: &audit)
        let left = harness.world.start(700, .agent)
        let stays = harness.world.start(710, .agent)
        await harness.send([.resynchronized])
        _ = await Self.take(2, from: &reader, audit: &audit)
        // Quiet first, so that the only sleeper on the clock is the one that waits to subscribe again.
        await harness.goQuiet()
        harness.provider.finish()
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: Self.timing.resubscribeAfter)
        await harness.provider.waitForSubscriptions(2)

        harness.world.tick(10)
        var record = harness.world.records[stays]
        record?.lastSeen = harness.world.time
        let before = await harness.service.eventsTaken
        harness.provider.send([record.map(ProcessEvent.appeared), .resynchronized].compactMap(\.self))
        await harness.service.waitUntilTaken(before + 2)
        let events = await Self.take(3, from: &reader, audit: &audit)
        #expect(SeamDriver.shape(events) == ["gap sourceFailed", "ended 700", "changed 710"])
        #expect(events[1].session?.root == engineRoot(left))
        #expect(events[1].session?.end?.isInsideGap == true)
        #expect(await harness.service.snapshot().counts.resubscriptions == 1)
        #expect(audit.violations.isEmpty)
        await harness.service.stop()
    }

    @Test func `attention: the agent processes of live sessions, with whether a screen watches, cleared at the end`()
        async
    {
        var harness = await Harness()
        let root = harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        await harness.provider.waitForAttention { $0 == Attention(isWatched: false, focus: [root]) }
        await harness.service.setWatched(true)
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
        await harness.service.replaceRecognizer(EngineRegistry.matcher(sequence: 2, other: true))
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
        await harness.service.stop()
        #expect(await task.value <= 1)
    }

    @Test func `a provider that reports every start exactly makes starts exact; one that looks does not`() {
        #expect(Service.startsAreExact(.demo))
        var looking = ProcessCapabilities.demo
        looking.interval = .seconds(5)
        #expect(!Service.startsAreExact(looking))
    }
}
