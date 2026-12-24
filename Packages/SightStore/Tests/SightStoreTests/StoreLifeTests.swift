// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

/// How one run of the app keeps the pipeline's time and what is stored together (store.md §7), without a database.
struct StoreLifeTests {
    /// A start at store time 10,000 and monotonic 500, on a store that was used before.
    private static let start = ClockGuard.step(
        ClockState(lastStoreTime: 9000),
        now: ClockReading(wall: Date(timeIntervalSince1970: 10000), monotonic: 500)
    ).state

    /// The clocks some seconds after the start, with the wall clock set some seconds off, which is followed.
    private static func step(_ state: ClockState, after seconds: Double, off: Double) -> ClockState {
        ClockGuard.step(
            state,
            now: ClockReading(wall: Date(timeIntervalSince1970: 10000 + seconds + off), monotonic: 500 + seconds),
            wallIsClear: true
        ).state
    }

    /// A step of the clocks some seconds after the start, with the wall clock set some seconds off, and by how much
    /// what is stored moves then.
    struct Step: Sendable {
        let after: Double
        let off: Double
        let moves: Double

        init(_ after: Double, off: Double, moves: Double) {
            self.after = after
            self.off = off
            self.moves = moves
        }
    }

    /// With how much further on the store's time is than the pipeline's in the end.
    @Test(arguments: [
        ([Step(60, off: 0, moves: 0), Step(120, off: 0, moves: 0)], 0),
        ([Step(60, off: 3600, moves: 3600), Step(120, off: 3600, moves: 0)], 3600),
        ([Step(60, off: -3600, moves: -3600), Step(120, off: 0, moves: 3600)], 0),
        // Two seconds are no correction, and what is over a whole second stays behind.
        ([Step(60, off: 2, moves: 0), Step(120, off: 1.9, moves: 0), Step(180, off: 2.6, moves: 3)], 3),
        ([Step(60, off: 2.6, moves: 3), Step(120, off: 3.4, moves: 0), Step(180, off: 5.4, moves: 2)], 5),
        // Exactly at the end of the window it is followed, and after it no more.
        ([Step(900, off: 40, moves: 40), Step(960, off: 80, moves: 0)], 40),
        ([Step(899, off: 0, moves: 0), Step(901, off: 40, moves: 0), Step(960, off: 3600, moves: 0)], 0),
    ] as [([Step], Double)])
    func `what is stored moves with each correction by whole seconds`(steps: [Step], moved: Double) throws {
        var (state, life) = try (Self.start, #require(StoreLife(Self.start)))
        for step in steps {
            state = Self.step(state, after: step.after, off: step.off)
            #expect(life.follow(state) == step.moves, "after \(step.after) seconds")
            let monotonic = 500 + step.after
            #expect(life.storeTime(at: monotonic) == state.lastStoreTime)
            #expect(life.isSettled == (step.after >= 900))
            // What the pipeline gives now is stored within two seconds of store time.
            let given = Date(timeIntervalSince1970: life.pipelineTime(at: monotonic))
            #expect(abs(life.stored(given).stored - life.storeTime(at: monotonic)) <= 2.000_001)
        }
        #expect(life.moved == moved)
        #expect(life.storedStart == 10000 + moved)
    }

    @Test func `no correction moves the pipeline's time`() throws {
        var (state, life) = try (Self.start, #require(StoreLife(Self.start)))
        for (minute, off) in [0.0, 50, -7000, 1e8, 1.5].enumerated() {
            let after = Double(minute + 1) * 60
            state = Self.step(state, after: after, off: off)
            _ = life.follow(state)
            #expect(abs(life.pipelineTime(at: 500 + after) - 10000 - after) < 1e-6)
        }
    }

    @Test func `the drift that store time takes in once it is settled moves the pipeline's time and nothing stored`() {
        guard var life = StoreLife(Self.start) else { return }
        var state = Self.step(Self.start, after: 900, off: 0)
        #expect(life.follow(state) == 0)
        state = Self.step(state, after: 4500, off: 30)
        #expect(life.follow(state) == 0)
        #expect(life.pipelineTime(at: 5000) == 14530)
        #expect(life.storeTime(at: 5000) == 14530)
        #expect(life.moved == 0)
    }

    /// The first run ever follows no correction: it has no history to protect, and does not wait.
    @Test func `the first run ever is settled at once`() throws {
        let now = ClockReading(wall: Date(timeIntervalSince1970: 10000), monotonic: 500)
        let first = ClockGuard.step(ClockState(), now: now).state
        var life = try #require(StoreLife(first))
        #expect(life.isSettled)
        #expect(life.follow(Self.step(first, after: 60, off: 3600)) == 0)
        #expect(life.moved == 0)
        #expect(StoreLife(ClockState(lastStoreTime: 1)) == nil, "no step was taken")
    }

    @Test(arguments: [0.0, 3600, -3600, 17])
    func `a time goes to the store and back, and an earlier run's stays as it is`(moved: Double) throws {
        var life = try #require(StoreLife(Self.start))
        _ = life.follow(Self.step(Self.start, after: 60, off: moved))
        #expect(life.moved == moved)
        for seconds in [0.0, 0.25, 0.3333, 59.999, 1_000_000.0] {
            let given = Date(timeIntervalSince1970: 10000 + seconds)
            #expect(life.stored(given) == given.addingTimeInterval(moved))
            #expect(life.given(life.stored(given)) == given)
        }
        // Store time went back only where nothing stood, so an earlier time is before both.
        let earlier = Date(timeIntervalSince1970: 10000 - 3600.5)
        #expect(life.stored(earlier) == earlier)
        #expect(life.given(earlier) == earlier)
    }

    /// Two times that were equal stay equal, however they were moved, and so does the order of any two.
    @Test func `a time moved in two steps is the time moved at once`() {
        var random = SeededGenerator(state: 7)
        for _ in 0 ..< 10000 {
            let time = Double.random(in: 1.7e9 ... 2.1e9, using: &random)
            let first = Double.random(in: -4e7 ... 4e7, using: &random).rounded()
            let second = Double.random(in: -4e7 ... 4e7, using: &random).rounded()
            #expect((time + first) + second == time + (first + second))
            let date = Date(timeIntervalSince1970: time)
            #expect(date.addingTimeInterval(first + second).stored == date.stored + first + second)
        }
    }

    @Test func `coverage moves by the nearest whole number of minutes`() {
        let nearest: [(Double, Int64)] = [(0, 0), (29, 0), (31, 1), (-29, 0), (-31, -1), (3600, 60), (-86430.5, -1441)]
        for (seconds, minutes) in nearest {
            #expect(StoreLife.minutes(in: seconds) == minutes)
        }
    }
}
