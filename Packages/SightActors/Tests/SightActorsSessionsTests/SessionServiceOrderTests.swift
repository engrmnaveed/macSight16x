// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// When the service settles, and in what order it sends attention and serves a stream, on a provider and a clock the
/// test drives. Every wait is on something the service, the provider or the clock does, and ends when the test's task
/// is cancelled, as its time limit does: a broken service is a failure, never a run that does not end.
@Suite("Session service: settling, attention and readers", .hangCeiling)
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
        await harness.call { await $0.setWatched(true) }
        harness.provider.releaseAttention()
        await harness.service.waitUntilAttentionRounds(2)
        #expect(harness.provider.attentions.last == Attention(isWatched: true, focus: [root]))
        await harness.service.stop()
    }

    @Test func `while a send is held nothing more is asked of the provider, and then only the latest, once`() async {
        var harness = await Harness()
        let service = harness.service
        let first = harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        await harness.provider.waitForAttention { $0 == Attention(isWatched: false, focus: [first]) }
        // The provider holds the send that says a screen watches, and with it the call that made it.
        harness.provider.holdAttention(\.isWatched)
        let held = Task { await service.setWatched(true) }
        await harness.provider.waitForHeldAttention()
        let asked = harness.provider.attentions
        // Meanwhile the attention changes twice: the screen stops watching, then a second session begins.
        await harness.call { await $0.setWatched(false) }
        harness.world.tick()
        let second = harness.world.start(710, .agent)
        await harness.send()
        await harness.goQuiet()
        #expect(await service.snapshot().sessions.count == 2)
        #expect(harness.provider.attentions == asked)
        harness.provider.releaseAttention()
        #expect(await value(of: held) != nil)
        #expect(harness.provider.attentions == asked + [Attention(isWatched: false, focus: [first, second])])
        await service.stop()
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

    @Test func `a task cancelled while another waits on the same reader does not let the reader go under it`() async {
        var harness = await Harness()
        let service = harness.service
        let subscription = SessionSubscription(service: service)
        #expect(await service.nextEvent(for: subscription) == .resynchronized)
        let first = Task { await service.nextEvent(for: subscription) }
        await service.waitUntilReaderWaits(1)
        let second = Task { await service.nextEvent(for: subscription) }
        await service.waitUntilReaderWaits(2)
        first.cancel()
        #expect(await value(of: first) == .some(nil))
        #expect(await service.state.isSubscribed(0))
        // The other gets the reader's next event: not a new reader's opening, and not nothing.
        harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        let event = await value(of: second)
        #expect(SeamDriver.shape([event].compactMap(\.self).compactMap(\.self)) == ["opened 700"])
        #expect(await service.readerCount == 1)
        // The last task cancelled on it lets it go.
        let last = Task { await service.nextEvent(for: subscription) }
        last.cancel()
        #expect(await value(of: last) == .some(nil))
        #expect(await service.readerCount == 0)
        await service.stop()
    }

    @Test func `a stream two tasks share, one of them cancelled, still gives the other its next event`() async {
        var harness = await Harness()
        let service = harness.service
        let stream = service.events()
        var opening = stream.makeAsyncIterator()
        #expect(await opening.next() == .resynchronized)
        let tasks = (0 ..< 2).map { _ in
            Task {
                var events: [SessionEvent] = []
                for await event in stream {
                    events.append(event)
                }
                return events
            }
        }
        await service.waitUntilReaderWaits(2)
        tasks[0].cancel()
        #expect(await value(of: tasks[0]) == [])
        harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        // The stream itself ends with the task that was cancelled: the other gets no event after this one.
        #expect(await SeamDriver.shape(value(of: tasks[1]) ?? []) == ["opened 700"])
        await service.stop()
    }
}
