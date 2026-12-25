// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The session service that is told to forget everything, over a provider and a clock the test drives: afterwards it
/// is a service started at that moment, whatever was under way. Every wait is on something the service, the provider
/// or the clock does, and ends when the test's task is cancelled, as its time limit does.
@Suite("Session service: forgetting everything", .hangCeiling)
struct SessionServiceForgettingTests {
    typealias Harness = SessionServiceTests.Harness
    typealias Reader = SessionServiceTests.Reader

    /// What the service is at when it is told.
    enum UnderWay: CaseIterable {
        case theOpening
        case nothing
        /// A moment that is not settled yet, and the wait for the stream to go quiet.
        case aMoment
        case aResync
        case theWaitToSubscribeAgain
        case aSecondOpening
        /// A send of attention the provider does not come back from.
        case sendingAttention
    }

    /// The file it is given then: another one than before.
    private static let file = EngineRegistry.matcher(sequence: 5, other: false)
    /// What the wall clock says then: after every process so far has started.
    private static let then = EngineWorld.began.addingTimeInterval(1.5)

    /// A service that was told of an agent with a tool, one that ended, and a shell, and is at `underWay`.
    private static func harness(_ underWay: UnderWay) async -> Harness {
        var harness = await Harness(wallTime: then)
        let agent = harness.world.start(700, .agent)
        harness.world.start(701, .curl, parent: agent)
        let ended = harness.world.start(710, .otherAgent)
        harness.world.start(800, .shell)
        guard underWay != .theOpening else {
            await harness.send()
            return harness
        }
        if underWay == .sendingAttention {
            harness.provider.holdAttention(thoughCancelled: true) { !$0.focus.isEmpty }
            await harness.send([.resynchronized])
            await harness.provider.waitForHeldAttention()
            return harness
        }
        await harness.send([.resynchronized, .firstPassEnded(harness.world.time)])
        await harness.goQuiet()
        harness.world.tick()
        harness.world.exit(ended)
        await harness.send()
        await harness.goQuiet()
        switch underWay {
        case .theOpening, .sendingAttention, .nothing: break
        case .aMoment:
            harness.world.tick()
            harness.world.start(702, .node, parent: agent)
            await harness.send()
        case .aResync:
            let from = harness.world.time
            harness.world.tick()
            let gap = ObservationGap(from: from, to: harness.world.time, reason: .subscriberFellBehind)
            await harness.send([gap.map(ProcessEvent.gap), harness.world.records[agent].map(ProcessEvent.appeared)]
                .compactMap(\.self))
        case .theWaitToSubscribeAgain, .aSecondOpening:
            harness.provider.finish()
            await harness.clock.waitForSleepers(1)
            guard underWay == .aSecondOpening else { break }
            harness.clock.advance(by: SessionServiceTests.timing.resubscribeAfter)
            await harness.provider.waitForSubscriptions(2)
            await harness.send([harness.world.records[agent].map(ProcessEvent.appeared)].compactMap(\.self))
        }
        return harness
    }

    /// Tells the service to forget everything, in a task of its own: a test ends though the call never does.
    private func forget(_ harness: Harness) async {
        await harness.call { await $0.forgetEverything(using: Self.file) }
    }

    /// What the service says of every process of the world.
    private func says(_ harness: Harness) async -> SeamSays {
        await SeamSays(harness.service.state, of: harness.world.events.processes)
    }

    @Test(arguments: UnderWay.allCases)
    func `whatever is under way, it goes on as a service started then`(underWay: UnderWay) async throws {
        var harness = await Self.harness(underWay)
        let changes = await harness.service.snapshot().changeCount
        let subscriptions = harness.provider.subscriptions
        await forget(harness)

        // One that did not forget does not subscribe again: nothing below would come.
        try #require(await says(harness).isNothing)
        #expect(await harness.service.snapshot().changeCount > changes)
        // Nothing it waited for is waited for still: neither a quiet stream nor to subscribe again.
        #expect(harness.clock.sleepers == 0)
        harness.provider.releaseAttention()
        await harness.provider.waitForSubscriptions(subscriptions + 1)

        let named = await (harness.service.state.engine.projectIDs as? CountingProjectIDs) ?? CountingProjectIDs()
        var fresh = await Harness(recognizer: Self.file, began: Self.then, projectIDs: named)
        fresh.world = harness.world
        for index in 0 ..< 3 {
            await harness.goOn(index)
            await fresh.goOn(index)
            // Only the new stream says that the first pass is over, whatever the one before it said.
            #expect(await harness.service.snapshot().firstPassEnded == (index > 0), "after step \(index)")
            #expect(await says(harness) == says(fresh), "after step \(index)")
            #expect(harness.provider.attentions.last == fresh.provider.attentions.last)
        }
        #expect(await harness.service.snapshot().sessions.map(\.root.process.pid) == [700, 720])
        #expect(harness.provider.subscriptions == subscriptions + 1)
        await harness.service.stop()
        await fresh.service.stop()
    }

    @Test func `what runs is found again as new, and nothing before it is told`() async throws {
        var harness = await Self.harness(.nothing)
        await forget(harness)
        try #require(await says(harness).isNothing)
        await harness.provider.waitForSubscriptions(2)
        harness.world.tick(30)
        await harness.goOn(0)
        let snapshot = await harness.service.snapshot()
        let session = try #require(snapshot.sessions.first)
        #expect(snapshot.sessions.count == 1 && session.root.process.pid == 700)
        // The agent and its tool are found running, neither seen to start, in no gap.
        #expect(!session.firstSeenIsStart && session.gaps.latest == nil)
        #expect(session.counts.membersRunning == 1 && session.counts.joined == 1)
        #expect(snapshot.counts == SessionCounts() && snapshot.notObservedSince == nil)
        await harness.service.stop()
    }

    @Test func `every reader's stream ends, and a new one has the new opening`() async throws {
        var harness = await Self.harness(.nothing)
        let service = harness.service
        var between = Reader(service, number: 0)
        _ = await between.take(1)
        // Two tasks that share a stream, both waiting.
        let shared = SessionSubscription(service: service)
        #expect(await service.nextEvent(for: shared) != nil)
        while await service.state.hasEvent(for: 1) {
            _ = await service.nextEvent(for: shared)
        }
        let waiting = [0, 1].map { _ in Task { await service.nextEvent(for: shared) } }
        await service.waitUntilReaderWaits(2)
        let unasked = service.events()

        await forget(harness)
        try #require(await service.readerCount == 0)
        for task in waiting {
            #expect(await value(of: task) == .some(nil))
        }
        // It had more to take of what is forgotten, and is given none of it.
        #expect(await between.iterator.next() == nil)
        #expect(await service.readerCount == 0)

        await harness.provider.waitForSubscriptions(2)
        await harness.goOn(0)
        var late = Reader(service, number: 2)
        #expect(await SeamDriver.shape(late.take(2)) == ["opened 700", "marker"])
        // One that had not asked yet has missed nothing.
        var asks = unasked.makeAsyncIterator()
        #expect(await asks.next().map { SeamDriver.shape([$0]) } == ["opened 700"])
        await service.stop()
    }

    @Test func `told twice at once, it begins again once more, on the last stream it asked for`() async {
        var harness = await Self.harness(.aMoment)
        let service = harness.service
        let calls = [0, 1].map { _ in Task { await service.forgetEverything(using: Self.file) } }
        for call in calls {
            #expect(await value(of: call) != nil)
        }
        while await !service.isParked, !Task.isCancelled {
            await Task.yield()
        }
        await harness.goOn(0)
        #expect(await service.snapshot().sessions.map(\.root.process.pid) == [700])
        #expect(await service.snapshot().counts == SessionCounts())
        await service.stop()
    }

    /// The quiet time passed while the service was away from the stream, so a settle is due once it is back. Told to
    /// forget before that, it has nothing of the new stream to settle.
    @Test func `a settle that was due is not due on the new stream`() async {
        let harness = await Self.harness(.sendingAttention)
        let service = harness.service
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: SessionServiceTests.timing.quietAfter)
        await service.waitUntilQuietWakes(1)
        await forget(harness)
        await harness.provider.waitForSubscriptions(2)
        await harness.provider.waitUntilAsked()
        #expect(await !service.waitsForQuiet)
        #expect(await service.quietSettles == 0)
        harness.provider.releaseAttention()
        await service.stop()
    }

    @Test func `one that was stopped forgets, and reads nothing`() async {
        let harness = await Self.harness(.nothing)
        await harness.service.stop()
        #expect(await !says(harness).isNothing)
        await forget(harness)
        #expect(await says(harness).isNothing)
        #expect(harness.provider.subscriptions == 1)
        var events = harness.service.events().makeAsyncIterator()
        #expect(await events.next() == nil)
    }

    /// The provider's stream holds an event for the service while it sends attention, and gives it though the task that
    /// asks was cancelled, as a buffered stream does. It is an event of what was forgotten.
    @Test func `an event that waits on the stream it left is never taken`() async throws {
        let provider = BufferingProvider()
        let clock = ManualClock()
        let service = await SessionService.start(
            provider: provider,
            recognizer: Self.file,
            began: EngineWorld.began,
            home: ProjectFixture.rule,
            bufferLimit: ProviderStream.bufferLimit,
            clock: clock,
            wallTime: { Self.then }
        )
        await provider.script.waitForSubscriptions(1)
        var world = EngineWorld()
        world.start(700, .agent)
        provider.script.holdAttention(thoughCancelled: true) { !$0.focus.isEmpty }
        provider.send(world.events + [.resynchronized], on: 0)
        await provider.script.waitForHeldAttention()
        let left = world.start(720, .agent)
        provider.send(world.events.suffix(1), on: 0)

        let call = Task { await service.forgetEverything(using: Self.file) }
        #expect(await value(of: call) != nil)
        try #require(await service.snapshot().sessions.isEmpty)
        let taken = await service.eventsTaken
        provider.script.releaseAttention()
        await provider.script.waitForSubscriptions(2)
        world.exit(left)
        let opening = world.events.openingAfter()
        provider.send(opening, on: 1)
        await service.waitUntilTaken(taken + opening.count)
        // Back at the stream first: a quiet time that passes while it sends attention starts over, and none comes.
        while await !service.isParked, !Task.isCancelled {
            await Task.yield()
        }
        await clock.waitForSleepers(1)
        clock.advance(by: SessionServiceTests.timing.quietAfter)
        await service.waitUntilQuietSettles(1)
        #expect(await service.eventsTaken == taken + opening.count)
        #expect(await service.attribution(of: left) == .notYetSeen)
        #expect(await service.snapshot().sessions.map(\.root.process.pid) == [700])
        await service.stop()
    }
}

private extension SessionServiceTests.Harness {
    /// What the world does once the service began again, step by step: the opening of the new stream; an agent that
    /// starts and one of the first agent's tools that ends, and with them the first pass over the signatures; and an
    /// agent of its own that runs a while later.
    mutating func goOn(_ step: Int) async {
        let pids = Dictionary(world.records.keys.map { ($0.pid, $0) }) { _, latest in latest }
        switch step {
        case 0:
            sent = world.events.count
            await send(world.events.openingAfter())
        case 1:
            world.tick()
            world.start(720, .agent, startedAt: 2_000_000)
            pids[701].map { world.exit($0) }
            await send([.firstPassEnded(world.time)])
        default:
            world.tick(40)
            pids[720].map { world.chdir($0, "/Users/example/dev/storefront") }
            pids[800].map { world.exec($0, .curl) }
            await send()
        }
        await goQuiet()
    }
}

/// A provider whose streams hold what is sent on them, and give it whether or not the task that asks was cancelled.
private struct BufferingProvider: ProcessProvider {
    /// What it was asked, and how its caller is held.
    let script = ScriptedProcessProvider()
    private let streams = WatchedState<[AsyncStream<ProcessEvent>.Continuation]>([])

    func capabilities() async -> ProcessCapabilities {
        await script.capabilities()
    }

    func events() -> AsyncStream<ProcessEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: ProcessEvent.self)
        streams.update { $0.append(continuation) }
        _ = script.events()
        return stream
    }

    func setProcessAttention(_ attention: Attention) async {
        await script.setProcessAttention(attention)
    }

    /// Sends events on the stream at `index` of those it gave.
    func send(_ events: some Sequence<ProcessEvent>, on index: Int) {
        for event in events {
            streams.now[index].yield(event)
        }
    }
}
