// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// Seeded made-up process trees, read by looks and by rounds of the fork watch in between: every stream keeps both
/// audits, a round reports only what the world holds at its moment, and a round's connection pass, which looks only at
/// what the round read, says exactly what a look's pass would say on the same reads.
struct SamplingRoundPropertyTests {
    @Test(arguments: 0 ..< 120)
    func `looks and rounds together keep the contract, and a round compares as a look would`(seed: Int) {
        var world = ForkedWorld(seed: UInt64(seed) &* 7919)
        var run = Run()
        var time = 0.0
        run.look(time, world.look())
        for step in 1 ... 60 {
            for _ in 0 ..< 1 + world.random.below(3) {
                world.step()
            }
            time += 0.05
            if step % 10 == 0 {
                run.look(time, world.look())
                continue
            }
            let found = world.round(knowing: run.state)
            let expected = Self.lookPassEvents(run.state, found, at: Fixture.at(time))
            let outcome = run.round(time, found)
            #expect(outcome.isCompleted)
            #expect(outcome.connectionEvents == expected, "seed \(seed), step \(step)")
            for event in outcome.processEvents {
                switch event {
                case let .appeared(process), let .changed(process):
                    #expect(world.holds(process), "seed \(seed), step \(step): \(event.summary)")
                case let .exited(process):
                    #expect(world.live[process.key.pid]?.key != process.key, "seed \(seed), step \(step)")
                case .gap, .resynchronized:
                    Issue.record("A round sent a gap or a marker")
                }
            }
            for case let .appeared(connection) in outcome.connectionEvents {
                #expect(world.holds(connection), "seed \(seed), step \(step)")
            }
        }
        #expect(run.violations.isEmpty, "seed \(seed): \(run.violations)")
    }

    /// The connection events a look's pass gives for what a round read, on a copy of the state after the round's
    /// process side, with the round's census: what the round's own pass must give too. The round's pass is run twice on
    /// further copies: without what it remembers from the round before, its state after must be the look's; with it,
    /// a round that compares nothing because nothing changed must have missed nothing the look's pass sees (no record
    /// is over the limit here, so a look's pass admits nothing that waits).
    static func lookPassEvents(_ state: SamplingState, _ found: RoundFindings, at moment: Date) -> [ConnectionEvent] {
        var copy = state
        guard let processes = copy.roundProcesses(at: moment, found: found, keeping: [], keepingExits: false) else {
            return []
        }
        var restricted = copy
        restricted.roundSockets = [:]
        let restrictedEvents = restricted.compareRoundConnections(
            processes.census,
            sockets: found.sockets,
            gone: processes.gone,
            at: moment
        )
        var cached = copy
        let cachedEvents = cached.compareRoundConnections(
            processes.census,
            sockets: found.sockets,
            gone: processes.gone,
            at: moment
        )
        let whole = copy.compareConnections(processes.census, sockets: found.sockets, at: moment).events
        #expect(restrictedEvents == whole, "the round's pass says what a look's would")
        #expect(restricted.open == copy.open)
        #expect(restricted.waitingConnections == copy.waitingConnections)
        #expect(restricted.socketHolders == copy.socketHolders)
        #expect(cachedEvents == whole, "a round that compared nothing missed what a look's pass sees")
        return whole
    }
}
