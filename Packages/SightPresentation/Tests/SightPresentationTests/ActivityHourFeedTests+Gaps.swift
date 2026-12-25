// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// What a long day says of a time in which Sight could not see, and of what is still connected, through the feed.
extension ActivityHourFeedTests {
    // MARK: Where Sight could not see

    /// The lines of a day in which Codex was connected to an address at each of some minutes after 9 AM, for a minute,
    /// with a gap in what Sight saw or none.
    private static func lines(at minutes: [Double], gap: ClosedRange<Double>? = nil) async throws -> [ActivityLine] {
        let agent = try LookedDay.subject("Codex", isAgent: true)
        let seen = try minutes.enumerated().map { place, minute in
            let first = 540 + minute
            return try LookedDay.connection(
                ConnectionID(rawValue: UUID()), of: agent, to: UInt8(place + 1),
                // The look a gap starts at is the last that saw anything until its end.
                seen: first ... (gap?.lowerBound == minute ? first : first + 1), isOver: true
            )
        }
        let gaps = try gap.map { try [Self.gap(540 + $0.lowerBound, 540 + $0.upperBound)] } ?? []
        let before = minutes.count { minute in gap.map { minute <= $0.lowerBound } ?? true }
        return try await timeline(
            seen.prefix(before) + gaps + seen.dropFirst(before) + [LookedDay.watermark(600)] + LookedDay.looks,
            at: 600
        ).lines
    }

    private static func gap(_ from: Double, _ to: Double) throws -> BurstGrouper.Input {
        try .gap(StreamGap(stream: .connections, gap: #require(ObservationGap(
            from: LookedDay.moment(from), to: LookedDay.moment(to), reason: .fellBehind
        ))))
    }

    /// No line goes on over a gap: a program seen on both sides of it has two.
    @Test func `a gap within an hour parts a program's line`() async throws {
        let minutes = [5.0, 10, 40, 45]
        #expect(try await Self.lines(at: minutes).map(\.spoken) == ["Codex was connected to 4 addresses."])
        let parted = try await Self.lines(at: minutes, gap: 15 ... 30)
        #expect(parted.map(\.spoken) == Array(repeating: "Codex was connected to 2 addresses.", count: 2))
        #expect(parted.map(\.time) == [LookedDay.moment(580), LookedDay.moment(545)])
        #expect(Set(parted.map(\.rowID)).count == 2)
    }

    /// A gap starts at a look, so what that look found was seen before it: its line does not go on after, and no time
    /// it opens to runs over the gap.
    @Test func `what the look before a gap found is before it`() async throws {
        let lines = try await Self.lines(at: [15, 40, 50], gap: 15 ... 30)
        #expect(lines.map(\.spoken) == [
            "Codex was connected to 2 addresses.", "Codex was connected to 198.51.100.1.",
        ])
        #expect(lines.map(\.time) == [LookedDay.moment(580), LookedDay.moment(555)])
        #expect(lines.first?.addresses?.listed.map(\.first) == [LookedDay.moment(590), LookedDay.moment(580)])
    }

    /// A connection found on both sides of a gap is one connection, first seen before it: it is in one line, and its
    /// times run from the first look that found it to the last.
    @Test func `one connection open on both sides of a gap is told once`() async throws {
        let agent = try LookedDay.subject("Codex", isAgent: true)
        let ids = [ConnectionID(rawValue: UUID()), ConnectionID(rawValue: UUID())]
        let inputs = try LookedDay.looks + [
            LookedDay.connection(ids[0], of: agent, to: 1, seen: 545 ... 546, isOver: true),
            LookedDay.connection(ids[1], of: agent, to: 2, seen: 550 ... 555, isOver: false),
            Self.gap(555, 570),
            LookedDay.connection(ids[1], of: agent, to: 2, seen: 550 ... 580, isOver: true),
            LookedDay.watermark(600),
        ]
        let lines = try await Self.timeline(inputs, at: 600).lines
        #expect(lines.map(\.spoken) == ["Codex was connected to 2 addresses."])
        let address = try #require(lines.first?.addresses?.listed.first)
        #expect(address.first == LookedDay.moment(550) && address.last == LookedDay.moment(580))
    }

    /// What the look before a gap found is gone at the look that ends it. When it went nobody saw, so its last time is
    /// the look that found it, and no time runs over the gap for it.
    @Test func `a connection that a gap hid the end of was last seen before the gap`() async throws {
        let agent = try LookedDay.subject("Codex", isAgent: true)
        let ids = [ConnectionID(rawValue: UUID()), ConnectionID(rawValue: UUID())]
        let inputs = try LookedDay.looks + [
            LookedDay.connection(ids[0], of: agent, to: 1, seen: 545 ... 546, isOver: true),
            LookedDay.connection(ids[1], of: agent, to: 2, seen: 550 ... 555, isOver: false),
            Self.gap(555, 570),
            LookedDay.connection(ids[1], of: agent, to: 2, seen: 550 ... 555, goneAt: 570),
            LookedDay.watermark(600),
        ]
        let address = try #require(try await Self.timeline(inputs, at: 600).lines.first?.addresses?.listed.first)
        #expect(address.first == LookedDay.moment(550) && address.last == LookedDay.moment(555))
    }

    /// A look a little late leaves a gap too, which is no longer than Sight waits between looks by itself.
    @Test func `a gap of a few seconds leaves a program's line whole`() async throws {
        let lines = try await Self.lines(at: [5, 15, 40, 45], gap: 15 ... 15 + 7.0 / 60)
        #expect(lines.map(\.spoken) == ["Codex was connected to 4 addresses."])
        let longer = try await Self.lines(at: [5, 15, 40, 45], gap: 15 ... 15 + 16.0 / 60)
        #expect(longer.count == 2)
    }

    /// At 1× such a gap has no line, since it parts nothing and tells a person nothing; one that parts lines has its
    /// own. At 4× each has a row, and the page never says at either that it told everything.
    @Test func `only a gap that parts lines has a line of its own`() async throws {
        for (seconds, told) in [(7.0, 0), (15, 0), (16, 1), (900, 1)] {
            let inputs = try [Self.gap(555, 555 + seconds / 60), LookedDay.watermark(600)] + LookedDay.looks
            let feed = Sampled.feed(ActivitySource { _ in inputs }, Clock(LookedDay.moment(600)))
            let lines = try await Sampled.read(feed)
            #expect(lines.gaps.count == told, "\(seconds) seconds")
            #expect(lines.mayHaveMissed)
            let table = try await Sampled.read(feed, depth: .detail)
            #expect(table.gaps.count == 1 && table.mayHaveMissed, "\(seconds) seconds")
            // And at 1× again, whatever was drawn between.
            #expect(try await Sampled.read(feed).gaps.count == told)
        }
    }

    /// The page says nothing of short connections on a day that a source counted, so no gap is left unsaid there.
    @Test func `a short gap has its line where every connection was counted`() async throws {
        let inputs = try [
            ActivityCompleteTests.seen(),
            ActivityCompleteTests.gap(
                .connections, from: NetworkDay.at(9, 30), to: NetworkDay.at(9, 30).addingTimeInterval(7)
            ),
        ]
        let timeline = try await Sampled.read(Sampled.feed(ActivitySource { moment in
            inputs + [.watermark(DemoActivity.watermark(at: moment))]
        }))
        #expect(timeline.gaps.map(\.text) == ["Sight may have missed connections for 7 seconds at 09:30."])
    }

    // MARK: What is still connected

    /// A connection that is still open is told of where it was first seen, in an hour long past: its line says so to
    /// the page, which leaves it in sight under that hour. No line of what is over does, nor one of what was only last
    /// seen connected.
    @Test func `a line of what is still connected says so to its hour`() async throws {
        let day = try LookedDay()
        let agent = try LookedDay.subject("Codex", isAgent: true)
        func open(_ place: UInt8, from minute: Double, last: Double) throws -> BurstGrouper.Input {
            try LookedDay.connection(
                ConnectionID(rawValue: UUID()), of: agent, to: place, seen: minute ... last, isOver: false
            )
        }
        let inputs = try day.inputs(through: 12 * 60)
        let going = try await Self.timeline([open(200, from: 190, last: 720)] + inputs, at: 720)
        #expect(going.lines.filter(\.isGoingOn).map(\.spoken) == ["Codex is connected to 198.51.100.200."])
        #expect(Self.groups(going).filter { $0.goingOnCount > 0 }.map(\.hour) == [LookedDay.moment(180)])
        // At noon nothing has been seen in the present hour yet, so every hour of the page is past, and closed.
        #expect(Self.inSight(going) == ["Codex is connected to 198.51.100.200."])
        let lost = try await Self.timeline([open(200, from: 190, last: 700)] + inputs, at: 720)
        #expect(lost.lines.contains { $0.spoken.hasPrefix("Codex was last seen connected to 198.51.100.200") })
        #expect(lost.lines.allSatisfy { !$0.isGoingOn } && Self.inSight(lost).isEmpty)
    }

    /// The lines in sight on a page that nobody has opened or closed anything on.
    private static func inSight(_ timeline: ActivityTimeline) -> [String] {
        groups(timeline).flatMap { $0.shown(isOpen: ActivityOpened().isOpen($0)) }.compactMap(\.line?.spoken)
    }

    /// Ten programs that each hold one connection since an hour of their own do not open ten hours: the page has ten
    /// closed hours with a line in sight under each. What an hour counts is all it holds, the rest too, and opening it
    /// shows that many.
    @Test func `ten programs that each hold one old connection leave ten lines in sight, and every hour closed`(
    ) async throws {
        let day = try LookedDay()
        let held = try (0 ..< 10).map { place in
            try LookedDay.connection(
                ConnectionID(rawValue: UUID()), of: day.subjects[place], to: UInt8(200 + place),
                seen: Double(place * 60 + 30) ... 720, isOver: false
            )
        }
        let without = try await Self.groups(Self.timeline(day.inputs(through: 12 * 60), at: 720))
        let timeline = try await Self.timeline(held + day.inputs(through: 12 * 60), at: 720)
        let groups = Self.groups(timeline)
        #expect(Self.inSight(timeline) == (0 ..< 10).reversed().map { place in
            "\(LookedDay.names[place]) is connected to 198.51.100.\(200 + place)."
        })
        #expect(groups.count == 12 && !groups.contains(where: ActivityOpened().isOpen))
        #expect(groups.map(\.goingOnCount) == [0, 0] + Array(repeating: 1, count: 10))
        let formatter = ActivityDemoTests.formatter
        for (group, before) in zip(groups, without) {
            #expect(group.lineCount == before.lineCount + group.goingOnCount)
            var opened = ActivityOpened()
            opened.toggle(group)
            #expect(group.shown(isOpen: opened.isOpen(group)).count == group.lineCount)
            let said = ActivitySpoken.header(group, now: timeline.now, formatter: formatter, isOpen: false).value
            let connected = group.goingOnCount == 1 ? ", 1 still connected" : ""
            #expect(said == "\(group.lineCount) events\(connected), Collapsed")
        }
    }
}
