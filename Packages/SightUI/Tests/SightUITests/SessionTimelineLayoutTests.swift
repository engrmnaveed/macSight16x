// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The Commands and Network lanes of a session's timeline as a pure layout (views.md §14.8): one scale a lane, and
/// nothing drawn for a figure that is not known. The widths are B7's lane at the first window and at the smallest.
struct SessionTimelineLayoutTests {
    typealias Timeline = AgentSessionTimeline
    typealias Samples = SessionSamples

    static let width: CGFloat = 680
    static let narrow: CGFloat = 460

    /// A calendar in a time zone, US English's formatter's own by default.
    static func calendar(_ zone: String = "UTC") throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return calendar
    }

    static func layout(_ timeline: Timeline, width: CGFloat = width) throws -> SessionTimelineLayout {
        try SessionTimelineLayout(timeline, width: width, calendar: calendar())
    }

    static func band(_ start: Double, _ end: Double, _ count: Observed<Int>) -> Timeline.Band {
        let from = Samples.time(9, 12)
        return Timeline.Band(
            start: from.addingTimeInterval(start * 60), end: from.addingTimeInterval(end * 60), count: count
        )
    }

    static func commands(_ bands: [Timeline.Band], width: CGFloat = width) throws -> SessionCommandLines {
        try layout(Samples.timeline(commands: .seen(bands, total: "")), width: width).commands
    }

    static func network(_ bars: [Timeline.Bar], width: CGFloat = width) throws -> SessionNetworkBars {
        try layout(Samples.timeline(network: .seen(bars, of: .data, marks: [], total: "")), width: width).network
    }

    @Test func `a lane is what the insets, the padding and the two columns leave`() {
        #expect(SessionLayout.laneWidth(content: 972) == Self.width)
        #expect(SessionLayout.laneWidth(content: 752) == Self.narrow)
        #expect(SessionLayout.laneWidth(content: 100) == 0)
    }

    // MARK: Commands

    @Test func `every line stands for the same number of commands, and the lines add up`() throws {
        for width in [Self.width, Self.narrow] {
            let lane = try Self.commands(Samples.bands, width: width)
            let perLine = try #require(lane.perLine)
            #expect(perLine == (width == Self.width ? 2 : 5))
            let expected = Samples.bands.map { band in
                guard case let .known(count) = band.count else { return 0 }
                return Int((Double(count) / Double(perLine)).rounded(.up))
            }
            #expect(lane.lines.count == expected.reduce(0, +))
        }
    }

    @Test func `a few commands are a line each, evenly apart from the stretch's start`() throws {
        // Ten minutes are 136 points: four lines, 34 apart.
        let lane = try Self.commands([Self.band(10, 20, .known(4))])
        #expect(lane.perLine == 1)
        #expect(lane.lines == [136, 170, 204, 238])
    }

    @Test func `lines are never closer than the frame's densest band`() throws {
        // A minute is 13.6 points, which holds four lines 3 apart: 30 commands need 10 a line.
        let lane = try Self.commands([Self.band(0, 1, .known(30)), Self.band(20, 40, .known(3))])
        #expect(lane.perLine == 10)
        #expect(lane.lines.count == 3 + 1)
        let gaps = zip(lane.lines, lane.lines.dropFirst()).map { $1 - $0 }
        #expect(gaps.allSatisfy { $0 >= SessionLayout.commandPeriod })
    }

    @Test func `a stretch that is not known draws no line and says so, and one with none only draws none`() throws {
        let known = try Self.commands([Self.band(0, 10, .known(4))])
        let mixed = try Self.commands([
            Self.band(0, 10, .known(4)), Self.band(20, 30, .unknown(.notReported)), Self.band(30, 40, .known(0)),
        ])
        #expect(mixed.lines == known.lines)
        #expect(mixed.hasUnknown && !known.hasUnknown)
        let none = try Self.commands([Self.band(0, 10, .known(0))])
        #expect(none.lines.isEmpty && none.perLine == nil && !none.hasUnknown)
        #expect(try Self.commands([Self.band(0, 10, .known(-3))]).hasUnknown)
    }

    @Test func `the largest count there is still lays out`() throws {
        let lane = try Self.commands([Self.band(0, 10, .known(.max)), Self.band(10, 20, .known(1))])
        #expect(!lane.lines.isEmpty && lane.lines.count <= 47)
    }

    @Test func `lines stay inside the lane, and a stretch outside the span draws none`() throws {
        let lane = try Self.commands([
            Self.band(-10, 5, .known(8)), Self.band(49.99, 80, .known(1)), Self.band(60, 70, .known(5)),
        ])
        #expect(lane.lines.count == 9)
        #expect(lane.lines.allSatisfy { $0 >= 0 && $0 + SessionLayout.commandLine <= Self.width })
    }

    // MARK: Network

    @Test func `a bar is as high as its amount against the tallest, from zero`() throws {
        let lane = try Self.network([
            Samples.bar(12, .exact(40_000_000)), Samples.bar(20, .exact(20_000_000)),
            Samples.bar(30, .exact(4_000_000)),
        ])
        #expect(lane.bars.count == 3)
        #expect(zip(lane.bars.map(\.height), [34, 17, 3.4]).allSatisfy { abs($0 - $1) < 0.001 })
        #expect(lane.tallest?.amount == .exact(40_000_000))
        // The same amounts a thousand times smaller are the same picture: the scale is in the words beside it.
        let small = try Self.network([
            Samples.bar(12, .exact(40000)), Samples.bar(20, .exact(20000)), Samples.bar(30, .exact(4000)),
        ])
        #expect(small.bars == lane.bars)
        #expect(small.tallest?.amount == .exact(40000))
    }

    @Test func `a small amount beside a large one is a point high, and nothing at all is no bar`() throws {
        let lane = try Self.network([
            Samples.bar(12, .exact(38_000_000)), Samples.bar(20, .exact(1)), Samples.bar(30, .exact(0)),
        ])
        #expect(lane.bars.map(\.height) == [34, 1])
        let none = try Self.network([Samples.bar(12, .exact(0))])
        #expect(none.bars.isEmpty && none.tallest == nil && !none.hasUnknown)
    }

    @Test func `an amount that is not known draws nothing and is said, never a bar of zero`() throws {
        let lane = try Self.network([
            Samples.bar(12, .exact(1000)), Samples.bar(20, .notKnown), Samples.bar(30, .exact(-5)),
        ])
        #expect(lane.bars.count == 1)
        #expect(lane.hasUnknown)
        let unknown = try Self.network([Samples.bar(20, .notKnown)])
        #expect(unknown.bars.isEmpty && unknown.tallest == nil && unknown.hasUnknown)
        // A negative amount cannot be right. It is one nobody knows, never a slice in which nothing moved.
        #expect(try Self.network([Samples.bar(20, .exact(-5))]) == unknown)
        #expect(try Self.network([Samples.bar(20, .atLeast(-5))]) == unknown)
    }

    /// The span's minutes from 9:12, at 680 for 50: 13.6 each.
    @Test func `the line the bars stand on is broken where a slice is not known, and nowhere else`() throws {
        let ground = { (bars: [Timeline.Bar]) in
            try Self.network(bars).ground.map { [$0.start, $0.end] }
        }
        #expect(try ground([]) == [[0, 680]], "a quiet lane has its whole line")
        #expect(try ground([Samples.bar(20, .exact(0)), Samples.bar(30, .atLeast(9))]) == [[0, 680]])
        #expect(try ground([Samples.bar(32, .notKnown)]) == [[0, 272], [285.5, 680]])
        // Two that follow each other are one break, in whatever order they come.
        #expect(try ground([Samples.bar(33, .notKnown), Samples.bar(32, .notKnown)]) == [[0, 272], [299, 680]])
        // The end of a lane read less far than now: the line stops there.
        #expect(try ground((59 ... 61).map { Samples.bar($0, .notKnown) }) == [[0, 639]])
        #expect(try ground([Samples.bar(12, .notKnown)]) == [[13.5, 680]])
        #expect(try ground((12 ... 61).map { Samples.bar($0, .notKnown) }).isEmpty)
    }

    @Test func `a lower bound is drawn to what is known, and one that is not the tallest is said`() throws {
        let tallest = try Self.network([Samples.bar(12, .atLeast(2000)), Samples.bar(20, .exact(1000))])
        #expect(tallest.bars.map(\.height) == [34, 17])
        #expect(tallest.tallest?.amount == .atLeast(2000) && !tallest.hasLowerBounds)
        let other = try Self.network([Samples.bar(12, .exact(2000)), Samples.bar(20, .atLeast(1000))])
        #expect(other.hasLowerBounds)
        // "At least nothing" draws no bar, and still is not whole.
        #expect(try Self.network([Samples.bar(12, .atLeast(0))]).hasLowerBounds)
    }

    @Test func `a bar starts at its slice's time and ends a point before the next`() throws {
        let lane = try Self.network([Samples.bar(32, .exact(10)), Samples.bar(33, .exact(10))])
        #expect(lane.bars.map(\.leading) == [272, 285.5])
        #expect(lane.bars.map(\.width) == [12.5, 12.5])
        #expect(lane.bars[0].leading + lane.bars[0].width < lane.bars[1].leading)
    }

    @Test func `a slice outside the span has no bar, and a very short one still shows`() throws {
        let start = Samples.time(9, 30)
        let lane = try Self.network([
            Samples.bar(5, .exact(99)),
            Timeline.Bar(start: start, end: start.addingTimeInterval(1), amount: .exact(10)),
            Timeline.Bar(start: start.addingTimeInterval(60), end: start, amount: .exact(10)),
        ])
        #expect(lane.bars.map(\.width) == [1])
        #expect(lane.tallest?.amount == .exact(10), "what is not drawn is not the scale")
    }

    @Test func `a bar in the span's last moments stands inside the lane's end`() throws {
        let lane = try Self.network([
            Samples.bar(61, .exact(10)),
            Timeline.Bar(start: Samples.now.addingTimeInterval(-1), end: Samples.now, amount: .exact(10)),
        ])
        #expect(lane.bars.count == 2)
        #expect(lane.bars.allSatisfy { $0.leading >= 0 && $0.leading + $0.width <= Self.width })
        #expect(lane.bars.last.map { $0.leading + $0.width } == Self.width)
    }

    @Test func `a lane that was not watched lays nothing out and is not a figure that is not known`() throws {
        let layout = try Self.layout(Samples.timeline(commands: .notWatched("no"), network: .notWatched("no")))
        #expect(layout.commands.lines.isEmpty && layout.network.bars.isEmpty && layout.marks.isEmpty)
        #expect(!layout.hasUnknown)
    }
}
