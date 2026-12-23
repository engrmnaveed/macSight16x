// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// The provider's fork watch within its bounds: the budget, the priority, a look that may not begin after waiting for a
/// round, and no rounds without a fork watch.
extension SamplingProviderForkWatchTests {
    @Test func `with the budget spent, notices stay with the watch, which wakes no one, until the budget refills`(
    ) async {
        // A round costs 30, a fork's listing and read 5: the round that starts watching the shell, at 1 ms, spends
        // 35 of the 60, and the budget refills 100 a second.
        let setup = Setup(budget: WatchBudget(perSecond: 100, burst: 60, reserve: 0, perRound: 30))
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        setup.clock.advance(to: Self.origin + .milliseconds(300))
        // Another account's child: read once, and not polled.
        let child = Fixture.facts(Self.child, parent: Self.shell, owner: Fixture.other)
        setup.processes.set([Fixture.facts(Self.shell), child])
        setup.watch.post(.forked(Self.shell))
        #expect(await Self.take(1, from: &iterator).map(\.summary) == ["appeared 11"])
        // That round and its seven reads leave 17.9: a fork now is left with the watch until 35 are held.
        setup.watch.post(.forked(Self.shell))
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .milliseconds(471)))
        #expect(setup.watch.waiting == 1)
        let rounds = await setup.provider.forkWatchCounts.rounds
        // Held back for want of budget: counted once, its time counted once it is taken.
        #expect(await setup.provider.forkWatchCounts.noticesHeldBack == 1)
        #expect(await setup.provider.forkWatchCounts.noticesHeldBackFor == .zero)
        let passes = setup.signing.passes
        setup.clock.advance(to: Self.origin + .milliseconds(471))
        #expect(await setup.signing.waitForPasses(passes + 1))
        #expect(setup.watch.waiting == 0)
        #expect(await setup.provider.forkWatchCounts.rounds == rounds + 1)
        #expect(await setup.provider.forkWatchCounts.noticesHeldBack == 1)
        #expect(await setup.provider.forkWatchCounts.noticesHeldBackFor == .milliseconds(171))
        await setup.provider.switchOff()
    }

    @Test func `rounds run at the default priority, above the looks' and not above the person's own work`() async {
        let setup = Setup()
        let rounds = PriorityNotingReads()
        let provider = SamplingProvider(
            configuration: Fixture.configuration(),
            processes: setup.processes,
            sockets: LimitedSockets([:]),
            signing: setup.signing,
            queue: setup.reads,
            clock: setup.clock,
            forkWatch: setup.watch,
            roundQueue: rounds
        )
        await provider.setProcessAttention(Attention(isWatched: false, focus: [Self.shell]))
        await provider.switchOn()
        let events: AsyncStream<ProcessEvent> = provider.events()
        var iterator = events.makeAsyncIterator()
        _ = await Self.take(2, from: &iterator)
        // The round that starts watching runs on the poll timer, the fork's on the watch's wake.
        setup.clock.advance(to: Self.origin + .milliseconds(1))
        #expect(await setup.signing.waitForPasses(2))
        #expect(setup.watch.watched == [Self.shell])
        setup.processes.set([Fixture.facts(Self.shell), Fixture.facts(Self.child, parent: Self.shell)])
        setup.clock.advance(to: Self.origin + .milliseconds(300))
        setup.watch.post(.forked(Self.shell))
        #expect(await Self.take(1, from: &iterator).map(\.summary) == ["appeared 11"])
        #expect(rounds.priorities.count >= 2)
        #expect(rounds.priorities.allSatisfy { $0 == .medium }, "\(rounds.priorities)")
        await provider.switchOff()
    }

    @Test func `a look that waited for a round and may not begin still has the notices that came in served`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        let second = Fixture.key(12, started: 3)
        setup.clock.advance(to: Self.origin + .milliseconds(300))
        setup.processes.set([Fixture.facts(Self.shell), Fixture.facts(Self.child, parent: Self.shell)])
        setup.reads.holdNext()
        setup.watch.post(.forked(Self.shell))
        #expect(await setup.reads.waitUntilHolding())
        // A look called now, before its slot, waits for the round; a fork meanwhile starts nothing, a round running.
        let look = await setup.provider.startLook()
        #expect(await setup.provider.looksWaiting == 1)
        setup.processes.set([
            Fixture.facts(Self.shell),
            Fixture.facts(Self.child, parent: Self.shell),
            Fixture.facts(second, parent: Self.shell),
        ])
        await setup.postAndServe(.forked(Self.shell))
        setup.reads.release()
        #expect(await value(of: look) != nil)
        // The look was not due and did not begin; the fork is served all the same, long before the next look: a round
        // is set for a microsecond after the one just run.
        let soon = Self.origin + .milliseconds(300) + .microseconds(1)
        #expect(await setup.clock.waitForSleeper(at: soon))
        setup.clock.advance(to: soon)
        #expect(await Self.take(2, from: &iterator).map(\.summary) == ["appeared 11", "appeared 12"])
        #expect(await setup.provider.looksCompleted == 1)
        await setup.provider.switchOff()
    }

    @Test func `with no fork watch the provider runs no rounds and counts no failures`() async {
        let clock = SteppedClock(continuous: Self.origin)
        let provider = SamplingProvider(
            configuration: Fixture.configuration(),
            processes: TreeProcesses([Fixture.facts(Self.shell)]),
            sockets: LimitedSockets([:]),
            signing: NotedSigning(),
            queue: GatedReads(),
            clock: clock
        )
        await provider.setProcessAttention(Attention(isWatched: true, focus: [Self.shell]))
        await provider.switchOn()
        for second in 1 ... 3 {
            // Between looks only the look's timer waits: no round is set, so the clock moving on runs none.
            #expect(await clock.waitForSleeper(at: Self.origin + .seconds(second)))
            #expect(await provider.pollDeadline == nil)
            clock.advance(to: Self.origin + .seconds(second - 1) + .milliseconds(10))
            #expect(clock.waiting == [Self.origin + .seconds(second)])
            clock.advance(to: Self.origin + .seconds(second))
        }
        #expect(await clock.waitForSleeper(at: Self.origin + .seconds(4)))
        #expect(await provider.looksCompleted == 4)
        let counts = await provider.forkWatchCounts
        #expect(counts == ForkWatchCounts(), "\(counts)")
        await provider.switchOff()
    }
}

private extension SamplingProvider {
    /// Starts a look, and returns once it waits for the round under way: an immediate task runs where it is started,
    /// here on the provider, as far as its first wait.
    func startLook() -> Task<Void, Never> {
        Task.immediate { await self.look() }
    }
}
