// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// The provider after a look whose process list failed: no round until a look completes (architecture §16.9).
extension SamplingProviderForkWatchTests {
    @Test func `after a failed look, notices stay with the watch and no round runs until a look completes`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        let rounds = await setup.provider.forkWatchCounts.rounds
        setup.processes.setListFails(true)
        setup.clock.advance(to: Self.origin + .seconds(5))
        // The look fails and sends nothing; the timer is set for the next.
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(10)))
        #expect(await setup.provider.looksCompleted == 1)
        setup.processes.set([Fixture.facts(Self.shell), Fixture.facts(Self.child, parent: Self.shell)])
        setup.clock.advance(to: Self.origin + .milliseconds(5300))
        await setup.postAndServe(.forked(Self.shell))
        // The fork is left with the watch: no round, and no poll timer beside the look's.
        #expect(setup.watch.waiting == 1)
        #expect(await setup.provider.forkWatchCounts.rounds == rounds)
        #expect(await setup.provider.pollDeadline == nil)
        #expect(setup.clock.waiting == [Self.origin + .seconds(10)])
        setup.processes.setListFails(false)
        setup.clock.advance(to: Self.origin + .seconds(10))
        let back = await Self.take(2, from: &iterator)
        #expect(back.map(\.summary) == ["gap sourceFailed", "appeared 11"])
        // One gap, from the latest round before the failure, the one that started watching the shell, to the look.
        let gap = ObservationGap(
            from: Fixture.start.addingTimeInterval(0.001),
            to: Fixture.start.addingTimeInterval(10),
            reason: .sourceFailed
        )
        #expect(back.first == gap.map { .gap($0) })
        // The notice is served after the look: a round is set a microsecond after it, and reads the shell again.
        let soon = Self.origin + .seconds(10) + .microseconds(1)
        #expect(await setup.clock.waitForSleeper(at: soon))
        #expect(setup.watch.waiting == 0)
        setup.processes.set([
            Fixture.facts(Self.shell, program: "example-b"),
            Fixture.facts(Self.child, parent: Self.shell),
        ])
        setup.clock.advance(to: soon)
        #expect(await Self.take(1, from: &iterator).map(\.summary) == ["changed 10"])
        #expect(await setup.provider.forkWatchCounts.rounds == rounds + 1)
        await setup.provider.switchOff()
    }
}
