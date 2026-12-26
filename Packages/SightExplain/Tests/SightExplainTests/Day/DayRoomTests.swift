// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
@testable import SightFlows
import Testing

/// What a stored day's telling has room for. A page keeps two of them for as long as it is there, and a dictionary
/// keeps the room it once had, so without this each holds the largest part that was ever read.
@Suite(.timeLimit(.minutes(20)))
struct DayRoomTests {
    // MARK: A dictionary

    /// How full one of a thousand is before and after: under a quarter it is made anew, and at a quarter it is not.
    @Test(arguments: [0, 1, 100, 200])
    func `a dictionary that is mostly empty gives its room back and keeps what is in it`(left: Int) {
        var numbers = Dictionary(uniqueKeysWithValues: (0 ..< 1000).map { ($0, -$0) })
        for number in left ..< 1000 {
            numbers[number] = nil
        }
        #expect(numbers.capacity >= 1000)
        let isMadeAnew = numbers.giveBackRoom()
        #expect(isMadeAnew && numbers == Dictionary(uniqueKeysWithValues: (0 ..< left).map { ($0, -$0) }))
        #expect(numbers.capacity <= 2 * max(left, 16))
        let isMadeTwice = numbers.giveBackRoom()
        #expect(!isMadeTwice)
    }

    @Test func `one that is a quarter full or has room for few keeps its room`() {
        var numbers = Dictionary(uniqueKeysWithValues: (0 ..< 1000).map { ($0, $0) })
        let room = numbers.capacity
        for number in (room + 3) / 4 ..< 1000 {
            numbers[number] = nil
        }
        var isMadeAnew = numbers.giveBackRoom()
        #expect(!isMadeAnew && numbers.capacity == room)
        var few: [Int: Int] = [:]
        few.reserveCapacity(40)
        isMadeAnew = few.giveBackRoom()
        #expect(!isMadeAnew && few.capacity >= 40)
    }

    /// One goes and one comes, over and under the mark, a hundred times.
    @Test func `one that hovers at the mark is made anew once`() {
        var numbers = Dictionary(uniqueKeysWithValues: (0 ..< 1000).map { ($0, $0) })
        let mark = numbers.capacity / 4
        for number in mark ..< 1000 {
            numbers[number] = nil
        }
        var times = 0
        for _ in 0 ..< 100 {
            numbers[mark - 1] = nil
            times += numbers.giveBackRoom() ? 1 : 0
            numbers[mark - 1] = 0
            numbers[mark] = 0
            times += numbers.giveBackRoom() ? 1 : 0
            numbers[mark] = nil
        }
        #expect(times == 1)
    }

    // MARK: A day

    /// A day of 600 connections that were over within the minute, but for the first few.
    private static func made(open: Int) throws -> (day: MadeDay, run: FlowRunID) {
        var day = MadeDay()
        let run = try day.open(at: 0)
        for number in 1 ... 600 {
            try day.add(number, in: run, at: Double(number) / 10)
            if number > open {
                try day.end(number, lastSeen: 65, at: 70)
            }
        }
        try day.read(run, through: 100)
        return (day, run)
    }

    @Test(arguments: [600, 50])
    func `once a day was read, there is room for what is open and not for all that came`(partSize: Int) async throws {
        let (day, run) = try Self.made(open: 5)
        let store = DayStore(day)
        var page = DayPage(over: store, partSize: partSize)
        try await page.read(at: 100)
        // In parts of fifty the ends lie past what was read of the beginnings, so all are followed until the last part.
        // The telling before that one is kept as well, until the next read.
        let first = try #require(await page.days.room.last)
        #expect(first.uses == 5 && first.has <= 64, "the five that are open are followed")

        // The day goes on from there: the five are seen again, and one of them ends.
        try await store.change { day in
            try day.end(5, lastSeen: 130, at: 140)
            try day.read(run, through: 160)
        }
        try await page.read(at: 160)
        #expect(await page.days.room.last?.uses == 4 && page.books == 1)
        #expect(await page.days.room.allSatisfy { $0.has <= 64 })
        #expect(page.records(of: 1).last?.lastSeen == Clock.at(160))
        #expect(page.records(of: 5).last?.end?.time == Clock.at(140))
        #expect(page.sums == page.sumsOfTheBook)
    }

    /// The page asks from where it stands, or from the start, as one that was told of the erase does. The tellings of
    /// the day that was erased go with that read, and none waits for the read after it.
    @Test(arguments: [false, true])
    func `the first read after an erase leaves nothing of the day before it`(isTold: Bool) async throws {
        let (day, run) = try Self.made(open: 5)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        try await store.change { try $0.read(run, through: 110) }
        try await page.read(at: 110)
        #expect(await page.days.room.map(\.uses) == [5, 5], "the page may go on from either")
        try await store.change { day in
            day = MadeDay()
            day.erased = 120
            _ = try day.open(at: 120)
        }
        if isTold {
            page = DayPage(page.days)
        }
        try await page.read(at: 160)
        #expect(await page.days.room.map(\.uses) == [0])
        #expect(page.position?.book.start == Clock.at(120))
    }

    /// With as many open as there is room for, nothing is made anew: the room is theirs.
    @Test func `a day that is mostly open keeps its room`() async throws {
        let (day, _) = try Self.made(open: 500)
        var page = DayPage(over: DayStore(day))
        try await page.read(at: 100)
        let room = try #require(await page.days.room.last)
        #expect(room.uses == 500 && room.has >= 500)
    }
}
