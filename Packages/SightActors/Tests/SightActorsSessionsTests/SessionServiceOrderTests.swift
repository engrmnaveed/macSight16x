// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// When the service settles, and in what order it sends attention and serves a stream, on a provider and a clock the
/// test drives. Every wait is on something the service, the provider or the clock does, and ends when the test's task
/// is cancelled, as its time limit does: a broken service is a failure, never a run that does not end.
@Suite("Session service: settling, attention and readers", .timeLimit(.minutes(1)))
struct SessionServiceOrderTests {
    typealias Harness = SessionServiceTests.Harness
    static let quiet = SessionServiceTests.timing.quietAfter

    @Test func `it never settles while events of the moment wait behind an attention call`() async {
        var harness = await Harness()
        harness.provider.holdAttention { !$0.focus.isEmpty }
        await harness.send([.resynchronized])
        let root = harness.world.start(700, .agent)
        harness.world.tick()
        // The first event of the next moment resolves the root's, which asks for attention; the second waits.
        harness.world.start(701, .shell, parent: root)
        harness.world.start(702, .shell, parent: root)
        let taken = await harness.service.eventsTaken
        harness.provider.send(Array(harness.world.events[harness.sent...]))
        harness.sent = harness.world.events.count
        await harness.provider.waitForHeldAttention()
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: Self.quiet)
        await harness.service.waitUntilQuietWakes(1)
        #expect(await harness.service.quietSettles == 0)
        harness.provider.releaseAttention()
        await harness.service.waitUntilTaken(taken + 3)
        await harness.goQuiet()
        #expect(await harness.service.snapshot().counts.eventsAfterSettle == 0)
        #expect(await harness.service.snapshot().sessions.first?.counts.membersRunning == 2)
        await harness.service.stop()
    }

    @Test func `it waits the quiet time again when an event comes while it waits`() async {
        var harness = await Harness()
        await harness.send([.resynchronized])
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: Self.quiet - .milliseconds(50))
        harness.world.start(700, .agent)
        await harness.send()
        // The first wait ends: an event came during it, so it waits again.
        harness.clock.advance(by: .milliseconds(50))
        await harness.service.waitUntilQuietWakes(1)
        #expect(await harness.service.quietSettles == 0)
        harness.clock.advance(by: Self.quiet)
        await harness.service.waitUntilQuietSettles(1)
        #expect(await harness.service.snapshot().sessions.count == 1)
        await harness.service.stop()
    }

    @Test func `while a source keeps failing, nothing wakes to settle`() async {
        var harness = await Harness()
        harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        // The quiet wait and, once the stream ends, the wait to subscribe again.
        harness.provider.finish()
        await harness.clock.waitForSleepers(2)
        harness.clock.advance(by: Self.quiet)
        await harness.service.waitUntilQuietWakes(1)
        #expect(await !harness.service.waitsForQuiet)
        for subscription in 2 ... 6 {
            harness.clock.advance(by: SessionServiceTests.timing.resubscribeAfter)
            await harness.provider.waitForSubscriptions(subscription)
            harness.provider.finish()
            await harness.clock.waitForSleepers(1)
        }
        #expect(await harness.service.quietWakes == 1)
        #expect(harness.clock.sleepers == 1)
        #expect(await harness.service.quietSettles == 0)
        await harness.service.stop()
    }

    @Test func `a quiet time that passes while it sends attention starts over once it is back at the stream`() async {
        var harness = await Harness()
        harness.provider.holdAttention { !$0.focus.isEmpty }
        await harness.send([.resynchronized])
        let root = harness.world.start(700, .agent)
        harness.world.tick()
        // The first event of the next moment resolves the root's, which asks for attention; nothing comes after it.
        harness.world.start(701, .shell, parent: root)
        await harness.send()
        await harness.provider.waitForHeldAttention()
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: Self.quiet)
        await harness.service.waitUntilQuietWakes(1)
        #expect(await !harness.service.waitsForQuiet)
        harness.provider.releaseAttention()
        await harness.clock.waitForSleepers(1)
        #expect(await harness.service.quietSettles == 0)
        await harness.goQuiet()
        #expect(await harness.service.snapshot().sessions.first?.counts.membersRunning == 1)
        #expect(await harness.service.snapshot().counts.eventsAfterSettle == 0)
        await harness.service.stop()
    }

    @Test func `the latest attention is the last one sent, when it changes during a send`() async {
        var harness = await Harness()
        harness.provider.holdAttention { !$0.focus.isEmpty }
        let root = harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        await harness.provider.waitForHeldAttention()
        // A screen starts watching while the provider still takes the attention before.
        await harness.service.setWatched(true)
        harness.provider.releaseAttention()
        await harness.service.waitUntilAttentionRounds(2)
        #expect(harness.provider.attentions.last == Attention(isWatched: true, focus: [root]))
        await harness.service.stop()
    }

    @Test func `two tasks on one reader's stream are both served, one event each, none left waiting`() async {
        var harness = await Harness()
        let service = harness.service
        let subscription = SessionSubscription(service: service)
        #expect(await service.nextEvent(for: subscription) == .resynchronized)
        let first = Task { await service.nextEvent(for: subscription) }
        let second = Task { await service.nextEvent(for: subscription) }
        await service.waitUntilReaderWaits(2)
        // Both wait, the second beside the first: a task put in another's place would never go on.
        guard await service.waitingTasks(of: 0) == 2 else {
            Issue.record("A task that waits on a reader's stream took another's place.")
            await service.stop()
            return
        }
        harness.world.start(700, .agent)
        harness.world.start(710, .agent)
        await harness.send([.resynchronized])
        let events = await [value(of: first), value(of: second)].compactMap(\.self).compactMap(\.self)
        #expect(SeamDriver.shape(events).sorted() == ["opened 700", "opened 710"])
        await service.stop()
    }
}
