// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What a day says of the times in which looks stopped at the most sockets one reads and left programs unread
/// (`StreamGap.leftProgramsUnread`), and where such a time meets one of the watch between two looks, the other of
/// Sight's two limits (`WatchLimitedDayTests`).
struct LookLimitedDayTests {
    typealias Seen = SessionTrafficSampledTests

    static func unread(_ from: Double, _ to: Double) throws -> BurstGrouper.Input {
        try Marks.gap(from, to, .lookLimited, stream: .processes)
    }

    static func missed(_ from: String, _ to: String) -> String {
        "Sight may have missed connections from \(from)\u{202F}AM to \(to)\u{202F}AM."
    }

    /// What Network, Activity at each depth, and the page of a session that ran all day say may have been missed.
    static func pages(_ inputs: [BurstGrouper.Input]) throws -> [[String]] {
        let session = try Ledgers.day(
            inputs, scope: LedgerScope(Sessions.claudeCode(), life: LedgerScope.Life(start: .began(Clock.start)))
        )
        let notice = Sentence.sessionNotice(session, source: .sampled, context: LedgerWords.context)?.text
        let network = try LedgerWords.summary([], and: inputs, source: .sampled).notes.map(\.text)
        let activity = Depth.allCases.map { depth in
            TimelineSummaryTests.summary(of: inputs, depth: depth, source: .sampled).notes.map(\.text)
        }
        return ([network] + activity).map { $0.filter { $0.contains("may have missed") } }
            + [notice.map { [$0.components(separatedBy: " Sight looks")[0]] } ?? []]
    }

    // MARK: - Half an hour of looks at the cap

    static let halfAnHour = 600.0 ... 2400.0

    @Test func `half an hour of them is one line with its true times, on every page that says it`() throws {
        let inputs = try [Self.unread(600, 1500), Self.unread(600, 2400)] + Seen.looking()
        #expect(try Self.pages(inputs) == Array(repeating: [Self.missed("12:10", "12:40")], count: 5))
    }

    /// One connection is open all along, and a new one is made each minute. Every look read the program whole.
    @Test func `the lines of a program that every look read whole are not cut`() throws {
        let app = try Actors.app("app-a")
        let place = try LedgerWords.address(3, .notCovered)
        func record(_ from: Double, _ to: Double, gone: Double?) throws -> BurstGrouper.Input {
            try Seen.seen(from, to, gone: gone).with { ($0.subject, $0.destination) = (app, place) }.input
        }
        let records = try [record(0, 3000, gone: nil)]
            + stride(from: 5.0, to: 3000, by: 60).map { try record($0, $0 + 10, gone: $0 + 15) }
        func bursts(_ others: [BurstGrouper.Input]) -> [Burst] {
            BurstGrouper.group(records + others + [Marks.watermark(3000)])
        }
        let limited = try [Self.unread(600, 2400)]
        #expect(bursts(limited).map(\.connections) == bursts([]).map(\.connections))
        #expect(bursts(limited).allSatisfy { burst in
            if case .gap = burst.seal?.reason {
                false
            } else {
                true
            }
        })
        let day = Ledgers.day(records + limited + [Marks.watermark(3000)])
        #expect(try Ledgers.only(day).users.named.map(\.isOpenNow) == [true])
    }

    /// Its connection was last seen as the first of those looks began, and one was found by the look that read it
    /// again. In between nobody saw the agent, which is not that it did nothing. A watch at its limit hid only programs
    /// that no look saw, so the lane is what the looks counted.
    @Test func `the lane of an agent nobody read is not known, and never nothing`() throws {
        let records = try [Seen.seen(10, 600, gone: 2400), Seen.seen(2400, 3000, 8)]
        let lane = try SessionTrafficTests.traffic(records, and: Seen.looking() + [Self.unread(600, 2400)])
        #expect(lane.measure == .connections)
        #expect(Set(lane.slices[11 ..< 40].map(\.amount)) == [.notKnown])
        #expect(lane.slices[..<10].allSatisfy { $0.amount == .exact(1) })
        #expect(lane.slices[41...].allSatisfy { $0.amount == .exact(1) })
        let watched = try SessionTrafficTests.traffic(
            records, and: Seen.looking() + [WatchLimitedDayTests.limited(600, 2400)]
        )
        #expect(Set(watched.slices[11 ..< 40].map(\.amount)) == [.exact(0)])
    }

    /// Every look saw which programs ran, so what goes by the processes is as whole as ever.
    @Test func `no quiet and no lane of commands goes by it`() throws {
        let limited = try Self.unread(650, 700)
        let today = ActorsToday([limited, Marks.watermark(3000)])
        #expect(today.latestGapEnd == nil && today.processGapEnds.isEmpty)
        #expect(today.mayHaveMissed(during: LedgerScope.Life(start: .began(Clock.at(660)))))
        let began = [10.0, 640, 900]
        #expect(try SessionCommandsTests.commands(began, and: [limited]) == SessionCommandsTests.commands(began))
    }

    // MARK: - Where the two limits meet

    /// The watch from 1:00 to 1:10, and looks at their cap from so many seconds after one o'clock to 1:20.
    @Test(arguments: [(0.0, true), (300, true), (600, true), (659, true), (660, false), (700, false)])
    func `one time of each is one where they overlap or lie less than a minute apart`(
        start: Double, isOne: Bool
    ) throws {
        let (first, last) = try (WatchLimitedDayTests.limited(3600, 4200), Self.unread(3600 + start, 4800))
        for inputs in [[first, last], [last, first]] {
            let gaps = Ledgers.day(inputs).coverage.gaps.map { [$0.from, $0.to] }
            #expect(gaps == (isOne
                    ? [[3600, 4800]] : [[3600, 4200], [3600 + start, 4800]]).map { $0.map(Clock.at) })
        }
        let one = Self.missed("1:00", "1:20")
        #expect(try Self.pages([first, last]).allSatisfy { $0 == [one] } == isOne)
    }

    /// One that lies inside another does not end it.
    @Test func `the last end stands, whichever began last`() throws {
        let inputs = try [
            Self.unread(3600, 4800), WatchLimitedDayTests.limited(3700, 3800), WatchLimitedDayTests.limited(4850, 4900),
        ]
        #expect(Ledgers.day(inputs).coverage.gaps.map { [$0.from, $0.to] } == [[3600, 4900].map(Clock.at)])
    }

    /// Four times, each of both limits, and one gap in the connections: five, on each page that counts.
    @Test func `such a time is counted once on every page that counts`() throws {
        let both = try WatchLimitedDayTests.hours(4) + (1 ... 4).map {
            try Self.unread(Double($0) * 3600 + 500, Double($0) * 3600 + 900)
        }
        let day = ["Sight may have missed connections 5 times on this day."]
        let session = ["Sight may have missed connections 5 times in this session."]
        #expect(try Self.pages(both + [LedgerWords.gap(20000, 20100)]) == [day, day, day, day, session])
    }

    @Test func `a session counts joined periods once and only if they overlap its life`() throws {
        let inputs = try [
            Self.unread(10, 20), WatchLimitedDayTests.limited(200, 220), Self.unread(240, 260),
            Self.unread(400, 440), Self.unread(400, 460), WatchLimitedDayTests.limited(600, 650),
        ]
        let life = LedgerScope.Life(start: .began(Clock.at(210)), foundGone: Clock.at(420))
        let session = try Ledgers.day(inputs.reversed(), scope: LedgerScope(Sessions.claudeCode(), life: life))
        let notice = Sentence.sessionNotice(session, source: .exact, context: LedgerWords.context)
        #expect(notice?.text == "Sight may have missed connections 2 times in this session.")
    }

    @Test func `a session with no gap on an ordinary day has no notice`() throws {
        let life = LedgerScope.Life(start: .began(Clock.at(100)), foundGone: Clock.at(300))
        let scope = try LedgerScope(Sessions.claudeCode(), life: life)
        let day = Ledgers.day([Marks.watermark(600)], scope: scope, at: 600)
        #expect(Sentence.sessionNotice(day, source: .exact, context: LedgerWords.context) == nil)
    }

    @Test func `a session on a day with too many gaps warns without a count`() throws {
        let periods = try (0 ..< 1028).map { index in
            let from = Double(index * 70)
            return try WatchLimitedDayTests.limited(from, from + 5)
        }
        let context = LedgerWords.context
        let day = Ledgers.day(periods)
        #expect(day.coverage.gaps.count == 1024 && day.coverage.gapsLeftOut == 4)
        #expect(LedgerNotes.times(day, isSampled: false, eachUpTo: 3, context.formatter)
            == ["Sight may have missed connections 1,028 times on this day."])
        // After every period, inside the overflow and spanning the cutoff, respectively.
        for start in [74000.0, 71750, 71600] {
            let life = LedgerScope.Life(start: .began(Clock.at(start)))
            let scope = try LedgerScope(Sessions.claudeCode(), life: life)
            let session = Ledgers.day(periods + [Marks.watermark(75000)], scope: scope, at: 75000)
            let warning = "Sight may have missed connections in this session."
            let notice = Sentence.sessionNotice(session, source: .exact, context: context)
            #expect(notice?.text == warning)
            #expect(notice?.reading(.styled).text == warning)
            let sampled = Sentence.sessionNotice(session, source: .sampled, context: context)
            #expect(sampled?.text == warning + " Sight looks at intervals, so short connections can be missed.")
        }
    }

    /// The session began in the watch's time and was gone before the looks'. It is told of the time Network tells of.
    @Test func `a session that ran in a part of it is told of all of it, and one between the two of none`() throws {
        let inputs = try [WatchLimitedDayTests.limited(3600, 4200), Self.unread(4250, 4800)]
        func gaps(_ began: Double, _ gone: Double) throws -> [[Date]] {
            let life = LedgerScope.Life(start: .began(Clock.at(began)), foundGone: Clock.at(gone))
            return try Ledgers.day(inputs, scope: LedgerScope(Sessions.claudeCode(), life: life))
                .coverage.gaps.map { [$0.from, $0.to] }
        }
        #expect(try gaps(4100, 4220) == [[3600, 4800].map(Clock.at)])
        #expect(try gaps(4210, 4240).isEmpty)
        #expect(try gaps(4900, 5000).isEmpty)
    }
}
