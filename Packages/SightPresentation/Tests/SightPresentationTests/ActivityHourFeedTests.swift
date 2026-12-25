// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// The Activity page of a day of many lines that only looks saw (views.md §12.4, §13.8), through the feed: a line for a
/// program in each hour of the clock, which opens to its addresses and stays one row while connections come and go, and
/// each hour's programs in words, for its header while it is closed.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct ActivityHourFeedTests {
    typealias Sampled = ActivitySampledDayTests
    typealias Clock = ActivityFeedTests.Clock

    private static let calendar = ActivityDemoTests.formatter.calendar

    /// A feed whose inputs a test sets by the minute of the day the clock stands at.
    private static func feed(
        _ clock: Clock,
        _ inputs: @escaping @Sendable (Date) -> [BurstGrouper.Input]
    ) -> ActivityFeed {
        Sampled.feed(ActivitySource(inputs: inputs), clock)
    }

    private static func timeline(_ inputs: [BurstGrouper.Input], at minute: Double) async throws -> ActivityTimeline {
        try await Sampled.read(feed(Clock(LookedDay.moment(minute))) { _ in inputs })
    }

    private static func groups(_ timeline: ActivityTimeline) -> [ActivityGroup] {
        ActivityGroups.make(
            timeline.entries(.all), now: timeline.now, calendar: calendar, programs: timeline.programs
        )
    }

    // MARK: The hours

    /// Every line stands under the hour its connections were first seen in, one for a program, and a closed hour's row
    /// names the programs of its own lines and no other's, with how many more there are.
    @Test func `each hour of a long day has its own lines, and names their programs`() async throws {
        let day = try LookedDay()
        let timeline = try await Self.timeline(day.inputs(through: 12 * 60), at: 12 * 60)
        let groups = Self.groups(timeline)
        #expect(groups.count == 12 && timeline.programs.count == 12)
        for (place, group) in groups.enumerated() {
            let hour = 11 - place
            #expect(group.hour == LookedDay.moment(Double(hour) * 60))
            let seen = LookedDay.names.indices.filter { LookedDay.isSeen($0, inHour: hour) }.map { LookedDay.names[$0] }
            #expect(group.lineCount == seen.count, "one line for each program at \(hour)")
            let expected = LookedDay.listed.filter(seen.contains)
            #expect(group.programs?.spoken
                == expected.prefix(3).map(Self.quoted).joined(separator: ", ") + ", and \(expected.count - 3) more")
        }
        #expect(timeline.lines.allSatisfy { $0.addresses?.listed.count == 2 })
    }

    /// A name of more than one word that no registry gives is quoted in the plain reading.
    private static func quoted(_ name: String) -> String {
        name.hasPrefix("Example") ? "\u{201C}\(name)\u{201D}" : name
    }

    /// A day of 200 lines or fewer is not told by hour and has no names; nor has one at another depth.
    @Test func `a short day and the table have no names of an hour`() async throws {
        #expect(try await Sampled.read(Sampled.feed()).programs.isEmpty)
        let inputs = try LookedDay().inputs(through: 12 * 60)
        let feed = Self.feed(Clock(LookedDay.moment(12 * 60))) { _ in inputs }
        #expect(try await Sampled.read(feed, depth: .detail).programs.isEmpty)
        #expect(try await Sampled.read(feed).programs.count == 12)
    }

    /// The names of an hour follow its lines as they come, and the day told as it comes is the day told at once.
    @Test func `told as it comes, a long day is the day told at once`() async throws {
        let day = try LookedDay()
        let all = try day.inputs(through: 12 * 60)
        let inputs: @Sendable (Date) -> [BurstGrouper.Input] = { now in
            all.filter { input in
                switch input {
                case let .connection(connection): connection.firstSeen <= now
                case .watermark: false
                case .gap, .lookedOnly: true
                }
            } + [.watermark(Watermark(connections: .known(now), processes: .known(now), now: now))]
        }
        let clock = Clock(LookedDay.moment(11 * 60))
        let kept = Self.feed(clock, inputs)
        for minute in [660, 660.1, 660.4, 661, 675, 680.2, 690, 719, 720] {
            clock.set(LookedDay.moment(minute))
            let told = try await Sampled.read(kept)
            let fresh = try await Sampled.read(Self.feed(clock, inputs))
            #expect(Sampled.compared(told) == Sampled.compared(fresh), "minute \(minute)")
            #expect(told.programs == fresh.programs && !told.programs.isEmpty, "minute \(minute)")
        }
    }

    /// An event that is not a connection is a line of its hour as any other: a program whose session started in it is
    /// among those the closed hour names, though it was connected to nothing then.
    @Test func `a session's start puts its program among the names of its hour`() async throws {
        let day = try LookedDay()
        let hour = try #require((0 ..< 12).first { !LookedDay.isSeen(0, inHour: $0) })
        let start = LookedDay.moment(Double(hour) * 60 + 30)
        let session = try SessionStart(subject: day.subjects[0], project: .unknown(.notReported), start: start)
        let inputs = try day.inputs(through: 12 * 60)
        for starts in [[], [session]] {
            let timeline = try await Sampled.read(Sampled.feed(
                ActivitySource(inputs: { _ in inputs }, sessionStarts: { _ in starts }),
                Clock(LookedDay.moment(12 * 60))
            ))
            let names = try #require(timeline.programs[LookedDay.moment(Double(hour) * 60)])
            #expect(names.spoken.contains("Claude Code") == !starts.isEmpty)
            let group = try #require(Self.groups(timeline).first { $0.hour == LookedDay.moment(Double(hour) * 60) })
            #expect(starts.isEmpty || group.entries.contains { $0.line?.spoken == "Claude Code started." })
        }
    }

    /// Where Sight could not see, no line goes on over the gap: a program seen on both sides of it has two.
    @Test func `a gap within an hour parts a program's line`() async throws {
        let agent = try LookedDay.subject("Codex", isAgent: true)
        let seen = try [(5.0, UInt8(1)), (10, 2), (40, 3), (45, 4)].map { minute, place in
            try LookedDay.connection(
                ConnectionID(rawValue: UUID()), of: agent, to: place, seen: 540 + minute ... 541 + minute, isOver: true
            )
        }
        let gap = try #require(ObservationGap(
            from: LookedDay.moment(555), to: LookedDay.moment(570), reason: .notRunning
        ))
        let end = [LookedDay.watermark(600)] + LookedDay.looks
        let whole = try await Self.timeline(seen + end, at: 600)
        #expect(whole.lines.map(\.spoken) == ["Codex was connected to 4 addresses."])
        let parted = try await Self.timeline(
            seen.prefix(2) + [.gap(StreamGap(stream: .connections, gap: gap))] + seen.suffix(2) + end, at: 600
        )
        #expect(parted.lines.map(\.spoken) == Array(repeating: "Codex was connected to 2 addresses.", count: 2))
        #expect(parted.lines.map(\.time) == [LookedDay.moment(580), LookedDay.moment(545)])
        #expect(Set(parted.lines.map(\.rowID)).count == 2)
    }

    // MARK: A line that opens

    /// The addresses of the sample day's longest line, each with its times, and none for a line of one address, a
    /// browser's, or one of this Mac.
    @Test func `a line of several addresses has them with their times`() async throws {
        let lines = try await Sampled.read(Sampled.feed(withSessions: true)).lines
        for line in lines {
            #expect((line.addresses != nil) == line.spoken.contains(" addresses."), "\(line.spoken)")
        }
        let line = try #require(lines.first { $0.spoken == "Claude Code was connected to 13 addresses." })
        let addresses = try #require(line.addresses)
        #expect(addresses.listed.count == 13 && addresses.more == nil)
        #expect(addresses.listed.map(\.first) == addresses.listed.map(\.first).sorted(by: >))
        #expect(addresses.listed.allSatisfy { address in
            address.first >= line.time && address.last.map { $0 >= address.first } == true
        })
        #expect(addresses.listed.last?.first == line.time, "the line stands at its first address's first moment")
    }

    /// A line of connections that are open is the same row when the oldest of them is over: what was the line's first
    /// connection leaves it, and a line the person opened stays open.
    @Test func `a line stays one row while connections come and go`() async throws {
        let agent = try LookedDay.subject("Codex", isAgent: true)
        // In the order they opened: a look's records are all of one moment, and go by their identifiers.
        let ids = try (1 ... 3).map { place in
            try ConnectionID(rawValue: #require(UUID(uuidString: "00000000-0000-4000-8000-00000000000\(place)")))
        }
        func seen(_ place: Int, last: Double, isOver: Bool = false) throws -> BurstGrouper.Input {
            try LookedDay.connection(
                ids[place], of: agent, to: UInt8(place + 1), seen: 540 + Double(place) * 15 ... last, isOver: isOver
            )
        }
        let changes = try LookedDay.looks + [
            seen(0, last: 556), seen(1, last: 556),
            seen(0, last: 571), seen(1, last: 571), seen(2, last: 571),
            seen(0, last: 575, isOver: true), seen(1, last: 580), seen(2, last: 580),
        ]
        let later = changes.count
        let clock = Clock(LookedDay.moment(556))
        let feed = Self.feed(clock) { now in
            let minute = now.timeIntervalSince(LookedDay.start) / 60
            return changes.prefix(minute < 560 ? later - 6 : minute < 572 ? later - 3 : later)
                + [LookedDay.watermark(minute)]
        }
        var rows: [ActivityLine] = []
        for minute in [556.0, 571, 580] {
            clock.set(LookedDay.moment(minute))
            let lines = try await Sampled.read(feed).lines
            try rows.append(#require(lines.first { $0.spoken.hasPrefix("Codex is connected to ") }))
        }
        #expect(rows.map(\.addresses?.listed.count) == [2, 3, 2])
        #expect(Set(rows.map(\.rowID)).count == 1)
        #expect(rows[2].id != rows[0].id, "its first connection is another")
        let over = try #require(try await Sampled.read(feed).lines.first { $0.spoken.contains(" was connected to ") })
        #expect(over.rowID != rows[0].rowID)
    }

    /// No two lines of a page are one row, whatever each stands for, and a line of the table is no line of the page.
    @Test func `every line of a page is a row of its own`() async throws {
        let inputs = try LookedDay().inputs(through: 12 * 60)
        let feeds = try [Self.feed(Clock(LookedDay.moment(720))) { _ in inputs }, Sampled.feed(withSessions: true)]
        for feed in feeds {
            let lines = try await Sampled.read(feed).lines
            #expect(Set(lines.map(\.rowID)).count == lines.count && Set(lines.map(\.id)).count == lines.count)
            let shared = lines.filter { $0.rowID != $0.id }
            #expect(!shared.isEmpty && shared.allSatisfy {
                $0.rowID.rawValue >= ActivityWording.firstSharedRow
                    && $0.rowID.rawValue < ActivityWording.firstEventIdentity
            })
        }
    }

    // MARK: A session's start

    /// On a day of looks a session's start is worked out from the looks, so neither its line nor its row of the table
    /// shows a second of its time; where a source saw it, both do.
    @Test(arguments: [DemoObserver.sampler, .everything])
    func `a session's start shows no seconds where only looks saw it`(observer: DemoObserver) async throws {
        let isSeen = observer == .everything
        let feed = try Sampled.feed(seenBy: observer, withSessions: true)
        let starts = try await Sampled.read(feed).lines.filter { $0.spoken.contains(" started ") }
        #expect(starts.count == 3 && starts.allSatisfy { $0.isToTheSecond == isSeen })
        let rows = try await Sampled.read(feed, depth: .detail).rows.filter { !$0.isConnection }
        #expect(rows.count == 3)
        #expect(rows.allSatisfy { $0.isToTheSecond == isSeen && $0.detail.sentence.isToTheSecond == isSeen })
        let line = try #require(starts.first)
        let later = line.time.addingTimeInterval(12)
        #expect(line.shownTime(now: later, formatter: ActivityDemoTests.formatter)
            == (isSeen ? "12 seconds ago" : "Just now"))
    }

    /// The start says itself how well its time is known, and the day's observer does not say it for it: on one day of
    /// looks a source may have seen one session start and worked out another's from the looks.
    @Test func `a session's start shows its seconds by its own mark, on any day`() async throws {
        for observer in [DemoObserver.sampler, .everything] {
            let activity = try ActivityDemoTests.activity(seenBy: observer)
            let starts = try activity.sessionStarts(through: ActivityDemoTests.scenario.now).enumerated().map {
                try SessionStart(
                    subject: $1.subject, project: $1.project, start: $1.start, isToTheSecond: $0.isMultiple(of: 2)
                )
            }
            let feed = Sampled.feed(ActivitySource(
                inputs: { activity.inputs(through: $0) }, sessionStarts: { _ in starts }
            ))
            let seen = Set(starts.filter(\.isToTheSecond).map(\.start))
            let lines = try await Sampled.read(feed).lines.filter { $0.spoken.contains(" started ") }
            #expect(lines.count == 3 && seen.count == 2)
            #expect(lines.allSatisfy { $0.isToTheSecond == seen.contains($0.time) }, "\(observer)")
            let rows = try await Sampled.read(feed, depth: .detail).rows.filter { !$0.isConnection }
            #expect(rows.count == 3 && rows.allSatisfy { $0.isToTheSecond == seen.contains($0.time) }, "\(observer)")
        }
    }

    /// Every other line and row is of a time that Sight has to the second.
    @Test func `no other line is without its seconds`() async throws {
        let feed = try Sampled.feed(withSessions: true)
        let lines = try await Sampled.read(feed).lines
        #expect(lines.count { !$0.isToTheSecond } == 3)
        let rows = try await Sampled.read(feed, depth: .detail).rows
        #expect(rows.count { !$0.isToTheSecond } == 3 && rows.count > 100)
    }
}
