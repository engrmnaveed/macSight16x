// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// No page waits for its turn at the day of who runs without an end (`DayTurns`), whatever becomes of the one that has
/// it, and whenever it is told to stop itself. `ActorsKeeperTests` has the reads that are dropped while they wait and
/// while their source owes them an answer.
@Suite(.timeLimit(.minutes(20)), .letsGoWithItsTime)
struct ActorsKeeperTurnTests {
    /// Its page went before the read came to its turn, so it is told to stop before it begins to wait and not after.
    @Test func `a read that is dropped before it asks does not wait`() async throws {
        let kept = try KeptDay([5])
        await kept.store.hold()
        async let first = kept.reader.read(at: 100)
        try await StoredDaysTests.eventually { await kept.store.waiting == 1 }
        for _ in 0 ..< 20 {
            let dropped = Task {
                while !Task.isCancelled {
                    await Task.yield()
                }
                return await kept.reader.reading(at: Clock.at(100))
            }
            dropped.cancel()
            #expect(await dropped.value == nil)
        }
        #expect(await kept.keeper.turns.waitingCount == 0)
        await kept.store.release()
        #expect(try await first.listed == [KeptDay.id(5)])
    }

    private struct Refused: Error {}

    /// The one that has the turn gets no answer but an error, while two more wait. Each of them reads after it.
    @Test func `a source that throws gives the turn on`() async throws {
        let kept = try KeptDay([5])
        let (days, gate) = (DayPage.days(over: kept.store), Refusals())
        let reader = AgentsReader(
            source: DaySource(
                browsers: .sampleDay,
                coverage: DayCoverage([.sampling]),
                tell: { position, moment in
                    guard await gate.lets() else { throw Refused() }
                    return try await days.tell(from: position, at: moment)
                },
                state: { ObserverState(.observing, since: nil, processesNotRead: .known(0)) }
            ),
            running: RunningSessions(kept.engine, personUserID: MadeMac.person)
        )
        let refused = Task { await reader.reading(at: Clock.at(100)) }
        try await StoredDaysTests.eventually { await gate.isAsked }
        async let second = reader.read(at: 100)
        async let third = reader.read(at: 100)
        try await StoredDaysTests.eventually { await reader.keeper.turns.waitingCount == 2 }
        await gate.refuse()
        #expect(await refused.value == nil)
        #expect(try await second.listed == [KeptDay.id(5)])
        #expect(try await third.listed == [KeptDay.id(5)])
    }
}

/// Holds the first ask of a source until a test has it refused, or its time is over, and lets every other one through.
private actor Refusals {
    private var held: CheckedContinuation<Void, Never>?
    private(set) var isAsked = false

    func lets() async -> Bool {
        guard !isAsked else { return true }
        isAsked = true
        if Holds.begin({ await self.refuse() }) {
            await withCheckedContinuation { held = $0 }
        }
        return false
    }

    func refuse() {
        held?.resume()
        held = nil
    }
}
