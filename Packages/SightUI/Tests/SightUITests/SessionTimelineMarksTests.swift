// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The marks, the reads and the axis of a session's timeline as a pure layout (views.md §14.8): each at its time, none
/// over another, and the axis at round times in the person's time zone.
struct SessionTimelineMarksTests {
    typealias Timeline = AgentSessionTimeline
    typealias Samples = SessionSamples
    typealias Lanes = SessionTimelineLayoutTests

    static func marks(_ marks: [(ActivityLine.Notice, Date)], width: CGFloat = 680) throws -> SessionTimelineLayout {
        try Lanes.layout(Samples.timeline(network: .seen(
            [], of: .data, marks: marks.map { Timeline.Mark(notice: $0, time: $1, spoken: "") }, total: ""
        )), width: width)
    }

    static func reads(_ times: [Date], width: CGFloat = 680) throws -> SessionTimelineLayout {
        try Lanes.layout(Samples.timeline(files: .seen(
            times.map { Timeline.Read(time: $0, words: AgentWords(plain: "Read a file")) }, total: ""
        )), width: width)
    }

    /// The stretch of the lane a mark is given.
    static func extent(_ mark: SessionTimelineLayout.Mark) -> ClosedRange<CGFloat> {
        mark.leading ... mark.leading + SessionLayout.markRoom
    }

    // MARK: Marks

    @Test func `a mark's glyph is at its time, and marks with room share a row`() throws {
        let layout = try Lanes.layout(Samples.watched)
        #expect(layout.marks.map(\.notice) == [.new, .stopped])
        #expect(layout.marks.map(\.count) == [1, 1])
        // 14 and 28 minutes into 50: B7's 28% and 56%.
        #expect(layout.marks.map(\.middle) == [190.4, 380.8])
        #expect(layout.marks.map(\.row) == [0, 0] && layout.markRows == 1)
        #expect(layout.marks.allSatisfy { !$0.isFlipped })
        #expect(layout.marks[0].leading == 185.4, "half a glyph before its time")
    }

    @Test func `marks of one kind too close to draw apart are one, with how many`() throws {
        let layout = try Self.marks([
            (.new, Samples.time(9, 22)), (.new, Samples.time(9, 20)), (.new, Samples.time(9, 24)),
            (.new, Samples.time(9, 40)),
        ])
        #expect(layout.marks.map(\.count) == [3, 1])
        #expect(abs(layout.marks[0].middle - 108.8) < 0.001, "at the first's time, 8 minutes into 50")
    }

    @Test func `marks of different kinds are never one, and take a row each where they would meet`() throws {
        let time = Samples.time(9, 30)
        let layout = try Self.marks([(.new, time), (.held, time), (.stopped, time)])
        #expect(layout.marks.count == 3)
        #expect(Set(layout.marks.map(\.row)) == [0, 1, 2] && layout.markRows == 3)
    }

    @Test func `a mark near the lane's end has its word before it`() throws {
        let layout = try Self.marks([(.new, Samples.time(10, 1))])
        let mark = try #require(layout.marks.first)
        #expect(mark.isFlipped)
        #expect(Self.extent(mark).upperBound == mark.middle + SessionLayout.markGlyph / 2)
        #expect(Self.extent(mark).lowerBound >= 0)
    }

    /// However many there are and wherever they fall, no two marks of a row overlap, none runs past the lane's end,
    /// and every one is counted.
    @Test(arguments: [CGFloat(680), 460])
    func `no mark runs into another or past the lane`(width: CGFloat) throws {
        var seed: UInt64 = 7
        for _ in 0 ..< 60 {
            let all = (0 ..< 40).map { _ -> (ActivityLine.Notice, Date) in
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                let notice = ActivityLine.Notice.allCases[Int(seed >> 60) % 3]
                return (notice, Samples.time(9, 12).addingTimeInterval(Double((seed >> 20) % 3000)))
            }
            let layout = try Self.marks(all, width: width)
            #expect(layout.marks.reduce(0) { $0 + $1.count } == 40)
            #expect(layout.markRows <= 6)
            for (place, mark) in layout.marks.enumerated() {
                #expect(Self.extent(mark).upperBound <= width + SessionLayout.markGlyph / 2)
                for other in layout.marks.dropFirst(place + 1) where other.row == mark.row {
                    let (one, two) = (Self.extent(mark), Self.extent(other))
                    #expect(one.upperBound <= two.lowerBound + 0.001 || two.upperBound <= one.lowerBound + 0.001)
                }
            }
        }
    }

    @Test func `a mark made as the page was is at the lane's end, not left out`() throws {
        let layout = try Self.marks([(.new, Samples.now.addingTimeInterval(3)), (.stopped, Samples.time(9, 0))])
        #expect(layout.marks.map(\.middle) == [0, 680])
        #expect(layout.marks.map(\.notice) == [.stopped, .new])
    }

    // MARK: Reads

    @Test func `a read's words have the room to the lane's end`() throws {
        let layout = try Lanes.layout(Samples.watched)
        let read = try #require(layout.reads.first)
        #expect(layout.reads.count == 1 && read.count == 1 && !read.isFlipped)
        #expect(abs(read.middle - 680 * 1675 / 3000) < 0.001)
        #expect(abs(read.wordsLeading + read.room - 680) < 0.001)
        #expect(read.wordsLeading == read.middle + 12 && read.diamondLeading == read.middle - 4)
    }

    @Test func `reads too close to draw apart are one, and a read near the end has its words before it`() throws {
        let layout = try Self.reads([Samples.time(9, 20), Samples.time(9, 21), Samples.time(10, 0)])
        #expect(layout.reads.map(\.count) == [2, 1])
        #expect(layout.reads.map(\.first) == [0, 2])
        let last = layout.reads[1]
        #expect(last.isFlipped && abs(last.wordsLeading + last.room - (last.middle - 12)) < 0.001)
        let first = layout.reads[0]
        #expect(last.row == first.row)
        #expect(last.wordsLeading >= first.middle + SessionLayout.readRoom - SessionLayout.diamond / 2 - 0.001)
        #expect(first.wordsLeading + first.room <= last.middle - SessionLayout.readRoom + SessionLayout.diamond)
    }

    // MARK: The axis

    static func ticks(
        from start: Date,
        minutes: Double,
        width: CGFloat = 680,
        zone: String = "UTC"
    ) throws -> [SessionAxis.Tick] {
        let end = start.addingTimeInterval(minutes * 60)
        let scale = SessionTimeScale(span: start ... end, width: width)
        return try SessionAxis.ticks(scale: scale, calendar: Lanes.calendar(zone), today: end)
    }

    /// Every length of a session read on 6 January, so that its first days are of the year before: at whatever step,
    /// a day with its year has the room it needs, and the day after New Year is told without one.
    @Test(arguments: [CGFloat(680), 460], [1.0, 3, 7, 9, 12, 16, 25, 60, 200, 700])
    func `days of another year have the room for it, and none runs into the next`(width: CGFloat, days: Double) throws {
        let calendar = try Lanes.calendar()
        let end = try #require(DateComponents(
            calendar: calendar, timeZone: calendar.timeZone, year: 2027, month: 1, day: 6, hour: 10
        ).date)
        let start = end.addingTimeInterval(-days * 86400)
        let ticks = try Self.ticks(from: start, minutes: days * 1440, width: width)
        let isOneYear = calendar.isDate(start, equalTo: end, toGranularity: .year)
        let room = isOneYear ? SessionLayout.tickRoom : SessionLayout.yearRoom
        #expect(!ticks.isEmpty && ticks.allSatisfy { $0.room == room })
        for (one, two) in zip(ticks, ticks.dropFirst()) {
            #expect(one.leading + one.room <= two.leading + 0.001)
        }
        for tick in ticks {
            #expect(tick.leading >= SessionLayout.startRoom)
            #expect(tick.leading + tick.room <= width - SessionLayout.endRoom)
        }
    }

    @Test(arguments: [CGFloat(680), 460])
    func `fifty minutes have B7's four times, ten apart`(width: CGFloat) throws {
        let ticks = try Self.ticks(from: Samples.time(9, 12), minutes: 50, width: width)
        #expect(ticks.map(\.time) == [20, 30, 40, 50].map { Samples.time(9, $0) })
        for (tick, share) in zip(ticks, [0.16, 0.36, 0.56, 0.76]) {
            #expect(abs(tick.middle - width * share) < 0.001)
        }
    }

    @Test(arguments: [7.0, 50, 95, 240, 602, 1440, 4000, 20000, 400_000, 5_000_000])
    func `however long the span, the times are round, apart and clear of the ends`(minutes: Double) throws {
        let ticks = try Self.ticks(from: Samples.time(0, 7), minutes: minutes)
        for tick in ticks {
            #expect(tick.middle - 28 >= SessionLayout.startRoom && tick.middle + 28 <= 680 - SessionLayout.endRoom)
        }
        for (one, two) in zip(ticks, ticks.dropFirst()) {
            #expect(two.middle - one.middle >= SessionLayout.tickRoom - 0.001)
        }
        if minutes >= 50 {
            #expect(!ticks.isEmpty)
        }
    }

    @Test func `the times are round in the person's own time zone`() throws {
        // 9:12 UTC is 14:57 in Kathmandu, 5 h 45 min ahead: its round times are at :05, :15 and so on in UTC.
        let ticks = try Self.ticks(from: Samples.time(9, 12), minutes: 50, zone: "Asia/Kathmandu")
        let calendar = try Lanes.calendar("Asia/Kathmandu")
        #expect(ticks.count >= 3)
        #expect(ticks.allSatisfy { calendar.component(.minute, from: $0.time) % 10 == 0 })
    }

    @Test func `a midnight inside the span says the day, and no other time does`() throws {
        let ticks = try Self.ticks(from: Samples.time(-3, 0), minutes: 360)
        let days = ticks.filter(\.startsDay)
        #expect(days.map(\.time) == [Samples.time(0, 0)])
        #expect(ticks.count > 1)
    }

    @Test func `a span with no length has no time on its axis and writes its start once`() throws {
        let timeline = Timeline(
            span: Samples.now ... Samples.now, endsNow: true, caption: "", commands: .seen([], total: ""),
            network: .seen(Samples.bars, of: .data, marks: Samples.marks, total: ""), files: .notWatched("")
        )
        let layout = try Lanes.layout(timeline)
        #expect(layout.ticks.isEmpty && !layout.showsStart)
        #expect(layout.network.bars.isEmpty)
        #expect(layout.marks.allSatisfy { $0.middle == 680 })
    }
}
