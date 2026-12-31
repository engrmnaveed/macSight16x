// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// The provider's status on scripted seams and a clock moved by hand: asked while a look's reads do not return, it
/// answers at once, says since when the look is under way, and then that the provider is overdue, so a stuck provider
/// shows as stuck and never as quiet; a look that returns late and one that fails say what they did. Every wait is for
/// something the provider did, never for time; a status that waited on a read would hang its test, which the suite's
/// ceiling then ends and names.
@Suite(.hangCeiling)
struct SamplingProviderStatusTests {
    static let origin = Duration.seconds(100)
    static let tool = Fixture.key(40, started: 3)

    struct Setup {
        let clock = SteppedClock(continuous: SamplingProviderStatusTests.origin)
        let processes = TreeProcesses([Fixture.facts(SamplingProviderStatusTests.tool)])
        let reads = GatedReads()
        let signing = NotedSigning()
        let provider: SamplingProvider

        init() {
            provider = SamplingProvider(
                configuration: Fixture.configuration(),
                processes: processes,
                sockets: LimitedSockets([:]),
                signing: signing,
                queue: reads,
                clock: clock
            )
        }

        /// Takes the opening, turns the provider on, takes the first look's report, and waits for the next look's
        /// timer. A subscriber joins when it first asks: asked before the first look, its opening is the marker alone,
        /// however soon that look completes.
        func start(_ iterator: inout AsyncStream<ProcessEvent>.Iterator) async -> Bool {
            guard await iterator.next() == .resynchronized else { return false }
            await provider.switchOn()
            guard await iterator.next()?.summary == "appeared 40" else { return false }
            return await clock.waitForSleeper(at: SamplingProviderStatusTests.origin + .seconds(5))
        }

        /// Moves the clock to `seconds` after the start, and holds the look that begins then in its reads.
        func holdLook(at seconds: Int64) async -> Bool {
            reads.holdNext()
            clock.advance(to: SamplingProviderStatusTests.origin + .seconds(seconds))
            return await reads.waitUntilHolding()
        }

        /// Lets the held look's reads return, and waits until the look, the second, has ended.
        func finishHeldLook() async -> Bool {
            reads.release()
            return await signing.waitForPasses(2)
        }

        /// The provider's status, asked while nothing else reads (`statusOffTheQueue`).
        func status(sourceLocation: SourceLocation = #_sourceLocation) async -> SamplingStatus {
            await statusOffTheQueue(provider, reads: reads, sourceLocation: sourceLocation)
        }
    }

    /// The provider's status, which must not go through the read queue: on this Mac that queue is serial, so a status
    /// asked through it would wait behind a stuck read. The scripted queue is not serial, so the test counts its calls
    /// across the status instead, at a moment when nothing else reads.
    static func statusOffTheQueue(
        _ provider: SamplingProvider,
        reads: GatedReads,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async -> SamplingStatus {
        let calls = reads.calls
        let status = await provider.status
        #expect(reads.calls == calls, "the status went through the read queue", sourceLocation: sourceLocation)
        return status
    }

    @Test func `both streams keep the original clock and shutdown joins a look already reading`() async throws {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        let stamp = setup.provider.streamTime
        try #require(await setup.start(&iterator))
        try #require(await setup.holdLook(at: 5))
        #expect(stamp() == setup.provider.streamStart.addingTimeInterval(5))
        let stopped = Task { await setup.provider.stopAndWait() }
        while await setup.provider.status.isOn, !Task.isCancelled {
            await Task.yield()
        }
        #expect(await setup.provider.status.lookUnderWaySince == stamp())
        setup.reads.release()
        await stopped.value
        #expect(await setup.provider.status.lookUnderWaySince == nil)
    }

    @Test func `a look whose reads do not return keeps its own begin and overdue time when turned off and on`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        #expect(await setup.holdLook(at: 5))
        // The person turns the sampler off and on, as one does to unstick it: the look still sticks.
        setup.clock.advance(to: Self.origin + .seconds(6))
        await setup.provider.switchOff()
        setup.clock.advance(to: Self.origin + .seconds(7))
        await setup.provider.switchOn()
        let turnedOn = await setup.status()
        #expect(turnedOn.isOn)
        #expect(turnedOn.lookUnderWaySince == Fixture.at(5))
        #expect(turnedOn.turnedOnSince == Fixture.at(7))
        #expect(!turnedOn.isOverdue)
        // It is overdue from the look's own time, not from the switch-on.
        setup.clock.advance(to: Self.origin + .seconds(12))
        let stuck = await setup.status()
        #expect(stuck.overdueSince == Fixture.at(11.25))
        #expect(stuck.lookUnderWaySince == Fixture.at(5))
        await setup.provider.switchOff()
        #expect(await setup.finishHeldLook())
        #expect(await setup.status().lookUnderWaySince == nil)
    }

    @Test func `while a look's reads do not return, the status answers at once: since when, then overdue`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        #expect(await setup.status().lookUnderWaySince == nil)
        #expect(await setup.holdLook(at: 5))
        // The provider's actor is free while the reads wait: the status is answered, and the look is under way.
        let reading = await setup.status()
        #expect(reading.moment == Fixture.at(5))
        #expect(reading.lookUnderWaySince == Fixture.at(5))
        #expect(!reading.isOverdue)
        #expect(reading.latestCompletedLook == Fixture.at(0))
        // Long past the look's interval and tolerance the reads still have not returned: the stream has said nothing
        // since the first look, and the status says the provider is overdue, from the time the next look was owed.
        setup.clock.advance(to: Self.origin + .seconds(30))
        let stuck = await setup.status()
        #expect(stuck.moment == Fixture.at(30))
        #expect(stuck.overdueSince == Fixture.at(11.25))
        #expect(stuck.lookUnderWaySince == Fixture.at(5))
        #expect(stuck.looksCompleted == 1)
        #expect(await setup.provider.looksCompleted == 1)
        #expect(setup.reads.isHolding)
        // Turned off, it is not overdue; the look under way finishes once its reads return.
        await setup.provider.switchOff()
        let off = await setup.status()
        #expect(!off.isOn && !off.isOverdue && off.lookUnderWaySince == Fixture.at(5))
        #expect(await setup.finishHeldLook())
        #expect(await setup.status().lookUnderWaySince == nil)
    }

    @Test func `a look that returns late leaves the provider overdue until the look after it, which sends the gap`(
    ) async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        setup.processes.set([Fixture.facts(Self.tool, program: "example-b")])
        #expect(await setup.holdLook(at: 5))
        setup.clock.advance(to: Self.origin + .seconds(12))
        #expect(await setup.status().overdueSince == Fixture.at(11.25))
        setup.reads.release()
        // The look completes, its sightings stamped with its begin.
        guard case let .changed(process)? = await iterator.next() else {
            Issue.record("The late look reported no change")
            return
        }
        #expect(process.lastSeen == Fixture.at(5))
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(15)))
        let returned = await setup.status()
        #expect(returned.lookUnderWaySince == nil)
        #expect(returned.latestCompletedLook == Fixture.at(5))
        #expect(returned.overdueSince == Fixture.at(11.25))
        #expect(returned.looksCompleted == 2)
        // The next look, on the grid after the late one's end, sends the gap over the span; then nothing is owed.
        setup.clock.advance(to: Self.origin + .seconds(15))
        let gap = await iterator.next()
        #expect(gap == ObservationGap(from: Fixture.at(5), to: Fixture.at(15), reason: .fellBehind).map { .gap($0) })
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(20)))
        let after = await setup.status()
        #expect(!after.isOverdue && after.lookUnderWaySince == nil)
        #expect(after.latestCompletedLook == Fixture.at(15))
        await setup.provider.switchOff()
    }

    @Test func `a look that begins late reads behind while its reads are under way, until it completes`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        // The timer was not run in time: the look due at 5 s begins at 7 s, and its reads are held.
        #expect(await setup.holdLook(at: 7))
        let late = await setup.status()
        #expect(late.lookUnderWaySince == Fixture.at(7))
        #expect(!late.isOverdue)
        #expect(late.lookUnderWayIsLate)
        setup.reads.release()
        #expect(await iterator.next() == ObservationGap(from: Fixture.at(0), to: Fixture.at(7), reason: .notRunning)
            .map { .gap($0) })
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(10)))
        let after = await setup.status()
        #expect(!after.lookUnderWayIsLate && after.lookUnderWaySince == nil && !after.isOverdue)
        await setup.provider.switchOff()
    }

    @Test func `a look that fails says so, not overdue while the next is on time, until a look completes`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        setup.processes.setListFails(true)
        setup.clock.advance(to: Self.origin + .seconds(5))
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(10)))
        let failed = await setup.status()
        #expect(failed.latestLookFailed)
        #expect(failed.latestCompletedLook == Fixture.at(0))
        #expect(failed.lookUnderWaySince == nil && !failed.isOverdue)
        #expect(failed.looksCompleted == 1)
        setup.processes.setListFails(false)
        setup.clock.advance(to: Self.origin + .seconds(10))
        #expect(await iterator.next()?.summary == "gap sourceFailed")
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(15)))
        let again = await setup.status()
        #expect(!again.latestLookFailed)
        #expect(again.latestCompletedLook == Fixture.at(10))
        await setup.provider.switchOff()
    }

    @Test func `a look that waits behind a round whose reads do not return shows the round, then the provider overdue`(
    ) async {
        let setup = SamplingProviderForkWatchTests.Setup()
        let shell = SamplingProviderForkWatchTests.shell
        let child = SamplingProviderForkWatchTests.child
        let origin = SamplingProviderForkWatchTests.origin
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        #expect(await setup.provider.status.processesWatched == 1)
        setup.clock.advance(to: origin + .milliseconds(4990))
        setup.processes.set([Fixture.facts(shell), Fixture.facts(child, parent: shell)])
        setup.reads.holdNext()
        setup.watch.post(.forked(shell))
        #expect(await setup.reads.waitUntilHolding())
        let round = await Self.statusOffTheQueue(setup.provider, reads: setup.reads)
        #expect(round.roundUnderWaySince == Fixture.at(4.99))
        #expect(round.lookUnderWaySince == nil && !round.isOverdue)
        // The look's slot comes and goes while the round's reads are held: the look waits, and the provider is overdue
        // from the time that look was owed, the slot at 5 s and its tolerance.
        setup.clock.advance(to: origin + .seconds(12))
        #expect(await setup.clock.waitUntilRead())
        #expect(await setup.provider.looksWaiting == 1)
        let behind = await Self.statusOffTheQueue(setup.provider, reads: setup.reads)
        #expect(behind.overdueSince == Fixture.at(6.25))
        #expect(behind.roundUnderWaySince == Fixture.at(4.99))
        #expect(behind.lookUnderWaySince == nil)
        setup.reads.release()
        // The round reports the child; the look that waited then runs, and sends a gap from the round to itself. The
        // round held it: the provider fell behind, it did not stop running.
        let taken = await SamplingProviderForkWatchTests.take(2, from: &iterator)
        #expect(taken.first?.summary == "appeared 11")
        guard case let .gap(gap)? = taken.last else {
            Issue.record("The look that waited sent no gap")
            return
        }
        #expect(gap.from == Fixture.at(4.99) && gap.to == Fixture.at(12))
        #expect(gap.reason == .fellBehind)
        #expect(await setup.clock.waitForSleeper(at: origin + .seconds(15)))
        let after = await setup.provider.status
        #expect(!after.isOverdue)
        #expect(after.latestCompletedLook == Fixture.at(12))
        await setup.provider.switchOff()
    }
}
