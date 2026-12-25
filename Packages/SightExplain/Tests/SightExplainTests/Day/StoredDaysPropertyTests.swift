// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// A day says the same however it is told: at once, in parts of any size, or little by little while the store grows.
/// The days are made up from seeds (`DayWorld`).
@Suite(.timeLimit(.minutes(20)))
struct StoredDaysPropertyTests {
    /// How many looks a day has: some hours of them would only repeat what these meet.
    private static let looks = 500

    /// The last two are days on which Sight was gone before it had read past midnight, after a page had asked.
    private static let seeds = Array(UInt64(1) ... 24) + [208, 242]

    @Test(arguments: seeds)
    func `a day told at once says what it said little by little`(seed: UInt64) async throws {
        var world = try DayWorld(seed: seed)
        var random = SplitMix(seed: seed ^ 0xDA7)
        let store = DayStore(world.day)
        var pages = [1, 3, 2000].map { DayPage(over: store, partSize: $0) }
        for _ in 0 ..< Self.looks {
            try world.step()
            await store.set(world.day)
            // Nobody asks for a day before it has begun.
            for index in pages.indices where world.now >= 0 && Int.random(in: 0 ..< 12, using: &random) == 0 {
                try await pages[index].read(at: world.now)
            }
        }
        pages += [1, 2, 7, 2000].map { DayPage(over: store, partSize: $0) }
        for index in pages.indices {
            try await pages[index].read(at: world.now)
        }
        // An ordinary day has one book, however its sessions, its gaps and its late looks fall. Only a gap that was
        // told of and became longer begins another, and a run that was told as going on and was over before midnight.
        let mostBooks = 1 + world.gapsGrown + world.runsOverBefore
        #expect(pages.allSatisfy { 1 ... mostBooks ~= $0.books }, "\(pages.map(\.books))")
        #expect(pages.suffix(4).allSatisfy { $0.books == 1 })
        let whole = try #require(pages.last)
        #expect(whole.bursts.count > 10)
        for page in pages {
            let (kept, given) = (page.actors(at: world.now), page.actorsOfTheWhole(at: world.now))
            let difference = ActorsLedgerPropertyTests.Facts(kept).difference(from: .init(given))
            #expect(difference == nil, "\(difference ?? "")")
        }
        for page in pages.dropLast() {
            #expect(BurstGrouperPropertyTests.difference(page.bursts, whole.bursts) == nil)
            #expect(page.ledger(at: world.now) == whole.ledger(at: world.now))
            #expect(page.actors(at: world.now).actors == whole.actors(at: world.now).actors)
            #expect(page.stretches == whole.stretches)
            #expect(page.readThrough == whole.readThrough)
        }
    }

    /// Between two answers a page is told of every change once, in the order the pages need, and of no moment later
    /// than what the watermark says was read.
    @Test(arguments: seeds)
    func `each answer goes on in order, and says no more than was read`(seed: UInt64) async throws {
        var world = try DayWorld(seed: seed)
        let store = DayStore(world.day)
        var page = DayPage(over: store, partSize: 5)
        for step in 0 ..< Self.looks {
            try world.step()
            guard step.isMultiple(of: 9), world.now >= 0 else { continue }
            await store.set(world.day)
            try await page.read(at: world.now)
        }
        var told = -Double.infinity
        var over: Set<ConnectionID> = []
        for answer in page.answers {
            let moments = answer.compactMap(\.moment).map { $0.timeIntervalSince(Clock.start) }
            #expect(moments == moments.sorted())
            #expect(moments.allSatisfy { $0 >= told })
            for record in answer.compactMap(\.record) {
                #expect(!over.contains(record.id), "Told again after its end")
                if record.end != nil {
                    over.insert(record.id)
                }
            }
            guard case let .watermark(watermark)? = answer.last else {
                Issue.record("An answer ends with a watermark")
                continue
            }
            if case let .known(through) = watermark.connections {
                told = through.timeIntervalSince(Clock.start)
                #expect(moments.last == told)
            }
        }
        let ended = world.day.rows.values.filter { row in
            row.record.facts.end.map { 0 ... told ~= $0.time.timeIntervalSince(Clock.start) } ?? false
        }
        #expect(over == Set(ended.map(\.record.facts.connection)))
        #expect(!over.isEmpty)
    }

    /// The days above meet what they are for.
    @Test func `the days have crashes, late looks and every kind of place`() throws {
        var crashes = 0
        var sleeps = 0
        var gapsGrown = 0
        var runsOverBefore = 0
        var notKept = 0
        var thisMac = 0
        for seed in Self.seeds {
            var world = try DayWorld(seed: seed)
            for _ in 0 ..< Self.looks {
                try world.step()
            }
            crashes += world.crashes
            sleeps += world.sleeps
            gapsGrown += world.gapsGrown
            runsOverBefore += world.runsOverBefore
            notKept += world.day.rows.values.count(where: \.record.facts.isFarEndNotKept)
            thisMac += world.day.rows.values.count { $0.record.destination.value?.kind == .thisMac }
        }
        #expect(crashes > 100 && sleeps > 100 && gapsGrown > 0 && notKept > 100 && thisMac > 100)
        #expect(runsOverBefore > 2, "Two seeds are there for it, and one of the others has it")
    }
}
