// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// When a day goes on, and what makes it begin again. Every wait is for something that happens; the limit is a ceiling
/// for a test that hangs. It is three times what this whole package has taken on GitHub, 370 seconds: a test there can
/// be over only when nearly all of them are.
@Suite(.timeLimit(.minutes(20)), .letsGoWithItsTime)
struct StoredDaysTests {
    /// A day with three connections of one run, read through 100: one that is over, one that is open, and one that is
    /// a program's whose place is not kept.
    private static func made() throws -> (day: MadeDay, run: FlowRunID) {
        var day = MadeDay()
        let run = try day.open(at: 0)
        try day.add(1, in: run, at: 10)
        try day.add(2, by: .program(2), to: .address(2), in: run, at: 20)
        try day.add(3, by: .program(3), to: .notKept, in: run, at: 30)
        try day.end(1, lastSeen: 35, at: 40)
        try day.read(run, through: 100)
        return (day, run)
    }

    // MARK: - Going on

    @Test func `a minute with nothing new says how far it was read, and keeps its mark`() async throws {
        let (day, run) = try Self.made()
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        let mark = page.position?.mark
        #expect(page.records.count == 6)

        // Nothing was read since.
        let same = try await page.read(at: 160)
        #expect(same.inputs.inputs.count == 1)
        #expect(page.position?.mark == mark && page.books == 1)
        #expect(page.readThrough == 100)

        // The looks go on, so the two that are open were seen again.
        try await store.change { try $0.read(run, through: 160) }
        let next = try await page.read(at: 160)
        #expect(next.inputs.inputs.count == 3)
        #expect(page.position?.mark != mark && page.books == 1)
        #expect(page.readThrough == 160)
    }

    /// A page that dropped an answer asks again from where it stands, and is given the same.
    @Test func `a page can go on from the position before the last`() async throws {
        let (day, run) = try Self.made()
        let store = DayStore(day)
        let page = DayPage(over: store)
        let first = try await page.days.tell(from: nil, at: Clock.at(100))
        try await store.change { try $0.read(run, through: 160) }
        let dropped = try await page.days.tell(from: first.inputs.position, at: Clock.at(160))
        #expect(dropped.inputs.follows == first.inputs.position)
        let again = try await page.days.tell(from: first.inputs.position, at: Clock.at(161))
        #expect(again.inputs.follows == first.inputs.position)
        #expect(again.inputs.inputs.count == dropped.inputs.inputs.count)
        // One that it never gave, or let go of, begins the day again.
        let next = try await page.days.tell(from: again.inputs.position, at: Clock.at(162))
        #expect(next.inputs.follows == again.inputs.position)
        let old = LedgerPosition(book: first.inputs.position.book, mark: 77)
        #expect(try await page.days.tell(from: old, at: Clock.at(163)).inputs.follows == nil)
    }

    /// The provider reports no more than so many at once, and one that waited is told of late, with its first sighting
    /// long past.
    @Test func `a connection that comes late takes nothing back`() async throws {
        let (day, run) = try Self.made()
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        try await store.change { day in
            try day.add(4, to: .address(4), in: run, at: 15)
            try day.read(run, through: 160)
        }
        try await page.read(at: 160)
        #expect(page.books == 1)
        #expect(page.records(of: 4).map(\.lastSeen) == [Clock.at(15), Clock.at(160)])
    }

    /// While the processes are not observed, or Sight is at one of its two limits, the gap in them is stored again and
    /// again, with a later end. No connection that was told of hangs on it, so the day is not told again each time.
    @Test(arguments: [GapReason.sourceFailed, .watchLimited, .lookLimited])
    func `a gap in the processes alone that grows takes nothing back`(reason: GapReason) async throws {
        let (day, run) = try Self.made()
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        var ends: [Date] = []
        for moment in [160.0, 220, 280] {
            try await store.change { day in
                day.gaps = []
                try day.gap(90, moment, .known(reason), in: [.processes])
                try day.read(run, through: moment)
            }
            try await page.read(at: moment)
            ends.append(Clock.at(moment))
            let told = page.inputs.compactMap { input -> Date? in
                guard case let .gap(gap) = input, gap.stream == .processes else { return nil }
                return gap.to
            }
            #expect(told == ends && page.books == 1)
        }
    }

    /// Its end was stored before the day was read that far. It is told once the day comes to it, and once.
    @Test func `an end that lies after what was read is told later`() async throws {
        let (day, run) = try Self.made()
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await store.change { day in
            try day.end(2, lastSeen: 105, at: 110)
            try day.read(run, through: 100, look: 110)
        }
        try await page.read(at: 110)
        #expect(page.records(of: 2).last?.end == nil)
        // The look that found it gone still saw the other, and is not read either.
        #expect(page.records(of: 3).last?.lastSeen == Clock.at(100))
        for through in [115.0, 120] {
            try await store.change { try $0.read(run, through: through) }
            try await page.read(at: 120)
            #expect(page.records(of: 2).map(\.lastSeen) == [20, 100, 105].map(Clock.at))
            #expect(page.records(of: 2).last?.end?.time == Clock.at(110) && page.books == 1)
        }
    }

    /// Another name for whom it was, once the answer is final. The pages move it.
    @Test func `an open connection that turns out another's is told of again`() async throws {
        let (day, _) = try Self.made()
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        try await store.change { try $0.change(2, by: .program(9)) }
        try await page.read(at: 160)
        #expect(page.books == 1)
        #expect(page.records(of: 2).last?.subject.name == .observed(ObservedString("tool-9")))
    }

    // MARK: - Beginning again

    /// What takes something back that was told, each alone.
    enum Cause: String, CaseIterable {
        case browserCleared, overAndCleared, clockCorrected, gapMoved, gapBefore, gapGrew, erased, cameTooLate

        func happen(to day: inout MadeDay, _ run: FlowRunID) throws {
            switch self {
            case .browserCleared:
                try day.change(2, by: .browser) { $0.farEndNotKept() }
            case .overAndCleared:
                try day.change(1, by: .browser) { $0.farEndNotKept() }
            case .clockCorrected:
                try day.move(run, by: 7)
                for number in 1 ... 3 {
                    try day.change(number) { facts in
                        try facts.with(
                            firstSeen: facts.firstSeen + 7, lastSeen: facts.lastSeen + 7,
                            end: facts.end.map {
                                try FlowEnd(time: $0.time + 7, isExact: false, isInsideGap: $0.isInsideGap)
                            }
                        )
                    }
                }
            case .gapMoved:
                day.gaps.removeAll { $0.from == Clock.at(41) }
                try day.gap(42, 45, .known(.fellBehind))
            case .gapBefore:
                try day.gap(50, 60, .known(.fellBehind))
            case .gapGrew:
                day.gaps.removeAll { $0.from == Clock.at(41) }
                try day.gap(41, 45, .known(.fellBehind))
            case .erased:
                day = MadeDay()
                day.erased = 110
                _ = try day.open(at: 110)
            case .cameTooLate:
                try day.add(4, in: run, at: 5)
                try day.end(4, lastSeen: 6, at: 7)
            }
        }
    }

    @Test(arguments: Cause.allCases)
    func `a day begins again when what was told no longer holds`(_ cause: Cause) async throws {
        let made = try Self.made()
        var day = made.day
        // Sight was not running for a while before it.
        try day.gap(-50, -5)
        try day.gap(41, 44, .known(.fellBehind))
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        #expect(page.books == 1)
        try await store.change { try cause.happen(to: &$0, made.run) }
        try await page.read(at: 160)
        #expect(page.books == 2)
        var other = DayPage(over: store)
        try await other.read(at: 160)
        #expect(page.ledger(at: 160) == other.ledger(at: 160))
        #expect(page.sums == page.sumsOfTheBook, "of the book before, an erased one too, nothing is held")
        #expect(page.position?.book.start == Clock.at(cause == .erased ? 110 : 0))
        #expect(page.position?.book.beganAtErase == (cause == .erased))
    }

    /// Its only sighting is the last moment that was read, so it lies before nothing that was told.
    @Test func `one that was over at the last moment read is known again when it changes`() async throws {
        var (day, run) = try Self.made()
        try day.add(4, to: .address(4), in: run, at: 100)
        try day.end(4, lastSeen: 100, at: 100)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        #expect(page.records(of: 4).last?.end?.time == Clock.at(100))
        try await store.change { try $0.change(4, by: .browser) { $0.farEndNotKept() } }
        try await page.read(at: 160)
        #expect(page.books == 2)
    }

    /// The stretch in which Sight looked was told by when the run began.
    @Test func `a day begins again when a run moves that saw no connection`() async throws {
        var day = MadeDay()
        let run = try day.open(at: -10)
        try day.read(run, through: 100)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        try await store.change { try $0.move(run, by: 1) }
        try await page.read(at: 160)
        #expect(page.books == 2)
    }

    @Test func `a day begins again at midnight, and when the Mac's time zone is another`() async throws {
        let (day, _) = try Self.made()
        let midnight = DayStart(Clock.start)
        let days = StoredDays(store: DayStore(day), sources: [.sampling], names: .made) { _ in midnight.latest }
        var page = DayPage(days)
        try await page.read(at: 100)
        midnight.set(Clock.at(25))
        try await page.read(at: 160)
        #expect(page.books == 2)
        #expect(page.position?.book.start == Clock.at(25))
        #expect(page.position?.book.beganAtErase == false)
        // One that is over by then is not of the day, unless it ended in it.
        #expect(Set(page.records.map(\.id)) == Set([1, 2, 3].map(MadeDay.id)))
        midnight.set(Clock.at(45))
        try await page.read(at: 160)
        #expect(Set(page.records.map(\.id)) == Set([2, 3].map(MadeDay.id)))
        #expect(page.sums == page.sumsOfTheBook && page.sums.dayStart == Clock.at(45))
    }

    /// Other names tell the whole day again, and the same names do not.
    @Test func `a day begins again with other names`() async throws {
        let (day, _) = try Self.made()
        var page = DayPage(over: DayStore(day))
        try await page.read(at: 100)
        await page.days.change(to: .made())
        try await page.read(at: 100)
        #expect(page.books == 1)
        await page.days.change(to: .made(browsers: BrowserList(bundlePaths: [], signatures: [])))
        try await page.read(at: 100)
        #expect(page.books == 2)
    }

    /// The names change while the store is read: what was read is told by neither.
    @Test func `names that change meanwhile are gone by`() async throws {
        let (day, _) = try Self.made()
        let entry = try #require(BundledRegistry.registry?.entries.first)
        let store = DayStore(day)
        let days = DayPage.days(over: store)
        await store.hold()
        let telling = Task { try await days.tell(from: nil, at: Clock.at(100)) }
        try await Self.eventually { await store.waiting == 1 }
        await days.change(to: .made(agents: [entry]))
        await store.release()
        await #expect(throws: CancellationError.self) { try await telling.value }
        #expect(await days.room.isEmpty)
    }

    @Test(arguments: [true, false])
    func `failed reads after a reset have no previous page to stand on`(namesChanged: Bool) async throws {
        let store = try DayStore(Self.made().day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        #expect(!page.records.isEmpty)
        if namesChanged {
            await page.days.change(to: .made(browsers: BrowserList(bundlePaths: [], signatures: [])))
        } else {
            await page.days.forget()
        }
        #expect(await page.days.room.isEmpty)
        await store.fail(.readFailed)
        let next = try await page.read(at: 160)
        #expect(next.inputs.follows == nil && next.closed == .notReadable)
        #expect(page.records.isEmpty && page.readThrough == nil)
        #expect(await page.days.room.isEmpty)
    }
}

// MARK: - Reading in parts

extension StoredDaysTests {
    /// Something is stored between two parts of the first read. A connection that is read after it changed comes again
    /// with the changes, and may have been told whole by then.
    @Test(arguments: [105.0, 25])
    func `what changes while a day is read is told once`(end: Double) async throws {
        let (day, run) = try Self.made()
        let store = DayStore(day)
        await store.afterNextPart { day in
            try day.end(2, lastSeen: end - 5, at: end)
            try day.add(4, to: .address(4), in: run, at: 105)
            try day.read(run, through: 105)
        }
        var page = DayPage(over: store, partSize: 1)
        try await page.read(at: 110)
        #expect(page.books == 1)
        #expect(page.records(of: 2).last?.end?.time == Clock.at(end))
        #expect(page.records(of: 2).count == 2)
        #expect(page.records(of: 4).count == 1)
        #expect(page.readThrough == 105)
        var whole = DayPage(over: store)
        try await whole.read(at: 110)
        #expect(page.ledger(at: 110) == whole.ledger(at: 110))
    }

    /// The erase comes between two parts: the first is of a day that is gone.
    @Test func `an erase while a day is read begins it again`() async throws {
        let (day, _) = try Self.made()
        let store = DayStore(day)
        await store.afterNextPart { day in
            day = MadeDay()
            day.erased = 101
            let run = try day.open(at: 101)
            try day.add(1, in: run, at: 102)
            try day.read(run, through: 105)
        }
        var page = DayPage(over: store, partSize: 1)
        try await page.read(at: 110)
        #expect(page.position?.book.start == Clock.at(101))
        // Of its one connection, as it was first seen and as it stands.
        #expect(page.records.map(\.firstSeen) == [Clock.at(102), Clock.at(102)])
    }

    /// The store changes under every try. The page is told that the day could not be read, and asks again later.
    @Test func `a day that will not hold still is not read for ever`() async throws {
        let (day, _) = try Self.made()
        let store = DayStore(day)
        let moments = DayStart(Clock.start)
        let days = StoredDays(store: store, sources: [.sampling], names: .made) { _ in moments.next() }
        let telling = try await days.tell(from: nil, at: Clock.at(100))
        #expect(telling.closed == .notReadable)
        #expect(telling.inputs.inputs.count == 1)
    }

    // MARK: - Asks that nobody waits for

    @Test func `an ask that another has passed ends, and so does one that was cancelled`() async throws {
        let (day, _) = try Self.made()
        let store = DayStore(day)
        let days = DayPage.days(over: store)
        await store.hold()
        let first = Task { try await days.tell(from: nil, at: Clock.at(100)) }
        try await Self.eventually { await store.waiting == 1 }
        let second = Task { try await days.tell(from: nil, at: Clock.at(101)) }
        try await Self.eventually { await store.waiting == 2 }
        await store.release()
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(try await second.value.inputs.follows == nil)

        await store.hold()
        let third = Task { try await days.tell(from: nil, at: Clock.at(102)) }
        try await Self.eventually { await store.waiting == 1 }
        third.cancel()
        await store.release()
        await #expect(throws: CancellationError.self) { try await third.value }
    }

    /// Waits until something is so, for as long as the test may take.
    static func eventually(_ isSo: () async -> Bool) async throws {
        while await !isSo() {
            try await Task.sleep(for: .milliseconds(1))
        }
    }
}
