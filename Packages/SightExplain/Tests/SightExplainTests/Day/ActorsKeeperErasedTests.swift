// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// What the keeper of who runs has of a day after the person erased it, by what it holds and not by what a page shows:
/// the next read may be hours away.
@Suite(.timeLimit(.minutes(20)), .letsGoWithItsTime)
struct ActorsKeeperErasedTests {
    /// The store after an erase at 101, with one session that connected since.
    private static func erased() throws -> MadeDay {
        var day = try KeptDay.day([6], from: 101)
        day.erased = 101
        return day
    }

    /// Whether nothing is held of any day.
    private static func holdsNothing(_ keeper: ActorsKeeper) async -> Bool {
        let (standing, ledger) = await (keeper.standing == nil, keeper.ledger == nil)
        let sessions = await keeper.sessions
        return standing && ledger && !sessions.wereRead && sessions.browsers.isEmpty
    }

    @Test func `at an erase everything held goes at once`() async throws {
        let kept = try KeptDay([5])
        _ = try await kept.reader.read(at: 100)
        #expect(await kept.keeper.ledger?.heldRecords ?? 0 > 0)
        #expect(await kept.keeper.sessions.wereRead)
        await kept.reader.dayBeganAgain()
        #expect(await Self.holdsNothing(kept.keeper))
    }

    @Test func `a queued session read loses its turn when the day changes`() async throws {
        let kept = try KeptDay([5])
        await kept.engine.hold()
        async let first = kept.reader.reading(at: Clock.at(100))
        try await StoredDaysTests.eventually { await kept.engine.waiting == 1 }
        async let waiting = kept.reader.reading(of: KeptDay.id(5), at: Clock.at(100))
        try await StoredDaysTests.eventually { await kept.keeper.turns.waitingCount == 1 }
        await kept.reader.dayBeganAgain()
        #expect(await kept.keeper.turns.waitingCount == 0)
        let session = await waiting
        #expect(session == nil)
        await kept.engine.release()
        let list = await first
        #expect(list == nil)
        #expect(await Self.holdsNothing(kept.keeper))
    }

    /// Only a new ask may get the day after the erase.
    @Test func `a read that is out at an erase gives nothing and the next gives the new day`() async throws {
        let kept = try KeptDay([5])
        await kept.store.hold()
        async let reading = kept.reader.reading(at: Clock.at(210))
        try await StoredDaysTests.eventually { await kept.store.waiting == 1 }
        try await kept.store.set(Self.erased())
        try await kept.engine.say(KeptDay.word([6], through: 201))
        await kept.reader.dayBeganAgain()
        #expect(await Self.holdsNothing(kept.keeper))
        await kept.store.release()
        let late = await reading
        #expect(late == nil)
        #expect(await Self.holdsNothing(kept.keeper))
        let read = try await kept.reader.read(at: 210)
        #expect(read.ledger.dayStart == Clock.at(101) && read.listed == [KeptDay.id(6)])
        #expect(try await read.facts(at: 210) == KeptDay.reader(kept.store, kept.engine).read(at: 210).facts(at: 210))
    }

    /// The day was told, and the engine is still to say who goes on.
    @Test func `a read that waits for the engine at an erase gives nothing of before it`() async throws {
        let kept = try KeptDay([5])
        await kept.engine.hold()
        async let reading = kept.reader.reading(at: Clock.at(210))
        try await StoredDaysTests.eventually { await kept.engine.waiting == 1 }
        #expect(await kept.keeper.ledger != nil)
        try await kept.store.set(Self.erased())
        await kept.reader.dayBeganAgain()
        #expect(await Self.holdsNothing(kept.keeper))
        try await kept.engine.say(KeptDay.word([6], through: 201))
        await kept.engine.release()
        let late = await reading
        #expect(late == nil)
        let read = try await kept.reader.read(at: 210)
        #expect(read.ledger.dayStart == Clock.at(101) && read.listed == [KeptDay.id(6)])
        #expect(read.facts(at: 210).actors.count == 2)
    }

    /// The erase comes between two parts of the day, and what was applied of it goes too.
    @Test func `an erase in the middle of a day leaves nothing of its first part`() async throws {
        let kept = try KeptDay([5, 7], partSize: 1)
        let keeper = kept.keeper
        let erased = try Self.erased()
        await kept.store.afterNextPart { day in day = erased }
        let read = try await kept.reader.read(at: 210)
        #expect(read.ledger.dayStart == Clock.at(101))
        #expect(await keeper.ledger?.heldRecords == read.ledger.heldRecords)
        #expect(try await read.facts(at: 210) == KeptDay.reader(kept.store, kept.engine).read(at: 210).facts(at: 210))
    }

    /// The feeds end their own reads at an erase. One that is told of it a moment before the keeper asks for a moment
    /// after the erase, and one that asked before gets a day that begins later than it asked for, with nothing in it
    /// that would be wrong.
    @Test func `a read of a moment before the erase says nothing of the day before`() async throws {
        let kept = try KeptDay([5])
        await kept.store.hold()
        async let reading = kept.reader.reading(at: Clock.at(100))
        try await StoredDaysTests.eventually { await kept.store.waiting == 1 }
        try await kept.store.set(Self.erased())
        await kept.reader.dayBeganAgain()
        await kept.store.release()
        let late = await reading
        #expect(late == nil)
        let read = try await kept.reader.read(at: 100)
        #expect(read.ledger.dayStart == Clock.at(101))
        #expect(read.facts(at: 100).actors.allSatisfy { $0.latestActivity >= Clock.at(101) })
    }
}
