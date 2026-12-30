// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
import SightUI
import Testing

/// The Activity page of a day that only the sampling provider saw (views.md §12.4, §13.8), through the feed as the app
/// makes it: a line for what one program was connected to and not for each address, in words that claim no more than
/// that a connection was open, and what Sight may have missed said once.
@Suite(.hangCeiling)
@MainActor
struct ActivitySampledDayTests {
    typealias Base = ActivityFeedTests
    typealias Demo = ActivityDemoTests
    typealias Row = ActivityDemoTests.Row

    static let looks = "Sight looks every 5 seconds, so short connections can be missed."
    static let noNames = "Sight can't see lookups on this Mac, so it has no names for these addresses."

    /// A feed of a day as one observer saw it, its session starts among the lines or not.
    static func feed(
        seenBy observer: DemoObserver = .sampler,
        withSessions: Bool = false,
        _ clock: Base.Clock = Base.Clock(Demo.scenario.now)
    ) throws -> ActivityFeed {
        try feed(.sampleDay(Demo.activity(seenBy: observer), hasStarts: withSessions), clock)
    }

    static func feed(_ source: DaySource, _ clock: Base.Clock = Base.Clock(Demo.scenario.now)) -> ActivityFeed {
        ActivityFeed.of(source, context: Demo.context, now: { clock.now })
    }

    /// The timeline a feed shows once it is read again.
    static func read(_ feed: ActivityFeed, depth: Depth = .glance) async throws -> ActivityTimeline {
        feed.setDepth(depth)
        feed.setShown(true)
        feed.refresh()
        await feed.settle()
        guard case let .timeline(timeline) = feed.page else {
            throw NoTimeline()
        }
        return timeline
    }

    struct NoTimeline: Error {}

    static func rows(_ timeline: ActivityTimeline) -> [Row] {
        timeline.lines.map { Row(Demo.formatter.clockTime($0.time), String($0.text.characters)) }
    }

    // MARK: The lines

    /// Pinned whole, so that a change to the inputs, the rule or the words shows here and is made knowingly. An address
    /// is worded as `SightExplain` names one.
    @Test func `the sampled day at 10:02 reads as pinned`() async throws {
        let rows = try await Self.rows(Self.read(Self.feed(withSessions: true)))
        #expect(rows.count == Self.pinned.count)
        for (index, (row, pin)) in zip(rows, Self.pinned).enumerated() {
            #expect(row == pin.row, "line \(index + 1)")
        }
        // Once by its own words, since the pins ask the rule: where no name can be known an address stands alone.
        #expect(rows.first == Row("10:01", "Claude Code is connected to 198.51.100.10."))
        // What a line for each burst would come to, beside these 32 and the three sessions' starts.
        let inputs = try Demo.activity(seenBy: .sampler).inputs(through: Demo.scenario.now)
        #expect(BurstGrouper.group(inputs).count == 135)
    }

    /// A line of the day: its time, and its words up to the one address it names, if it names one.
    struct Pin: Sendable {
        let time: String
        let words: String
        let address: InternetAddress?

        init(_ time: String, _ words: String, _ address: InternetAddress? = nil) {
            self.time = time
            self.words = words
            self.address = address
        }

        var row: Row {
            guard let address else { return Row(time, words) }
            let naming = Destination.Naming.address(address, nameUnknown: .notCovered)
            let place = Destination(naming: naming, claim: nil, category: nil, ownerKnown: false)
            return Row(time, "\(words) \(place.sentencePhrase(ActivityDemoTests.context)).")
        }
    }

    static let pinned = [
        Pin("10:01", "Claude Code is connected to", .ipv4(198, 51, 100, 10)),
        Pin("10:00", "Claude Code is connected to", .ipv4(198, 51, 100, 10)),
        // The first of the hour that a look found: Cursor's are of two seconds, and Sight looks every five.
        Pin("09:41", "Cursor was connected to", .ipv4(198, 51, 100, 21)),
        Pin("09:30", "OpenClaw is connected to", .ipv4(198, 51, 100, 70)),
        Pin("09:21", "Claude Code was connected to a program on this Mac."),
        Pin("09:18", "A tool Claude Code ran (curl) was connected to 2 addresses."),
        Pin("09:16", "A tool Claude Code ran (psql) was connected to a program on this Mac."),
        Pin("09:15", "Spotify was connected to", .ipv4(192, 0, 2, 23)),
        Pin("09:14", "A tool Claude Code ran (npm) was connected to", .ipv4(104, 16, 3, 35)),
        Pin("09:13", "A tool Claude Code ran (git) was connected to", .ipv4(198, 51, 100, 21)),
        Pin("09:12", "Claude Code was connected to 13 addresses."),
        Pin("09:12", "Claude Code started in acme-api."),
        Pin("09:10", "OpenClaw was connected to", .ipv4(198, 51, 100, 60)),
        Pin("09:05", "Slack was connected to", .ipv4(192, 0, 2, 20)),
        Pin("09:02", "Codex was connected to", .ipv4(198, 51, 100, 21)),
        Pin("09:02", "Mail was connected to", .ipv4(198, 51, 100, 60)),
        Pin("09:00", "Claude Code was connected to 4 addresses."),
        Pin("09:00", "Safari was online."),
        Pin("08:50", "Cursor was connected to", .ipv4(198, 51, 100, 21)),
        Pin("08:48", "Claude Code was connected to 2 addresses."),
        Pin("08:47", "Claude Code started in storefront-web."),
        Pin("08:41", "Xcode was connected to 3 addresses."),
        Pin("08:34", "aider was connected to", .ipv4(198, 51, 100, 10)),
        Pin("08:30", "OpenClaw was connected to", .ipv4(198, 51, 100, 60)),
        Pin("08:20", "Safari was online."),
        Pin("08:15", "Spotify was connected to", .ipv4(192, 0, 2, 22)),
        Pin("08:06", "Codex was connected to 4 addresses."),
        Pin("08:05", "Codex started in infra-scripts."),
        Pin("08:05", "Slack was connected to", .ipv4(192, 0, 2, 19)),
        Pin("08:02", "Mail was connected to 2 addresses."),
        Pin("07:50", "OpenClaw was connected to", .ipv4(198, 51, 100, 60)),
        Pin("03:10", "OpenClaw was connected to 2 addresses."),
        Pin("02:05", "OpenClaw was connected to 3 addresses."),
        Pin("01:15", "OpenClaw was connected to 2 addresses."),
        Pin("00:25", "OpenClaw was connected to 2 addresses."),
    ]

    /// No line of such a day claims that anything was said over a connection, or who opened it.
    @Test func `each line says that a connection was open, and no more`() async throws {
        let timeline = try await Self.read(Self.feed())
        for line in timeline.lines {
            for claim in ["talk", "contacted", " sent ", " received ", "New:", "working"] {
                #expect(!line.spoken.contains(claim), "\(claim)")
            }
            let says = [" is connected to ", " was connected to ", " was online.", " is online.", " was last seen "]
            #expect(says.contains { line.spoken.contains($0) })
        }
        #expect(!timeline.lines.isEmpty)
    }

    /// Each minute of the morning told as it comes, through one feed, is the day told at once by a new one.
    @Test func `told minute by minute, the lines are the day's told at once`() async throws {
        let clock = Base.Clock(Demo.scenario.now)
        let kept = try Self.feed(clock)
        for minute in stride(from: 90.0, through: 0, by: -1) {
            clock.set(Demo.scenario.now.addingTimeInterval(-minute * 60))
            let told = try await Self.read(kept)
            let fresh = try await Self.read(Self.feed(clock))
            #expect(Self.compared(told) == Self.compared(fresh), "\(minute) min before")
        }
        #expect(kept.burstsWorded > 0)
    }

    /// A line as compared: its identity, when it stands, its words, and its addresses with their times. Which row of
    /// the page it is belongs to the feed that shows it.
    static func compared(_ timeline: ActivityTimeline) -> [String] {
        timeline.lines.map { line in
            var parts = ["\(line.id.rawValue) \(line.time.timeIntervalSince1970) \(line.spoken)"]
            for address in line.addresses?.listed ?? [] {
                let last = address.last.map { "\($0.timeIntervalSince1970)" } ?? "now"
                parts.append("\(address.text) \(address.first.timeIntervalSince1970) \(last)")
            }
            return parts.joined(separator: ", ")
        }
    }

    /// The lines of what is over are not worded again while nothing joins them.
    @Test func `a minute later only what is open is worded again`() async throws {
        let changes = try Demo.activity(seenBy: .sampler).inputs(through: Demo.scenario.now)
        let clock = Base.Clock(Demo.scenario.now)
        let feed = Self.feed(
            .changes(coverage: .looks) { changes + [.watermark(DemoActivity.watermark(at: $0))] }, clock
        )
        let before = try await Self.read(feed)
        let first = feed.burstsWorded
        clock.set(Demo.scenario.now.addingTimeInterval(60))
        let after = try await Self.read(feed)
        let open = BurstGrouper.group(changes + [.watermark(DemoActivity.watermark(at: clock.now))])
            .filter(ActivityWording.readsAgainstTime)
        #expect(!open.isEmpty && open.count < first)
        #expect(feed.burstsWorded - first == open.count)
        #expect(after.lines.count == before.lines.count)
    }

    // MARK: The notes

    @Test func `what Sight may have missed is said once, at 1×`() async throws {
        let feed = try Self.feed()
        #expect(try await Self.read(feed).notes == [Self.looks, Self.noNames])
        #expect(try await Self.read(feed, depth: .detail).notes.isEmpty)
        #expect(try await Self.read(Self.feed(seenBy: .everything)).notes.isEmpty)
    }

    /// A day looked at and with nothing seen yet says that it was looked at, and that nothing was seen, not that
    /// nothing happened.
    @Test func `an empty day of looks says that Sight looks`() async throws {
        let start = Demo.scenario.dayStart
        let looked = try #require(LookedOnly(from: start, to: nil, interval: .seconds(5)))
        let timeline = try await Self.read(Self.feed(.changes(coverage: .looks) { moment in
            [.lookedOnly(looked), .watermark(DemoActivity.watermark(at: moment))]
        }))
        #expect(timeline.isEmpty && timeline.notes == [Self.looks])
        #expect(timeline.nothing == "Sight has seen nothing go online today." && timeline.mayHaveMissed)
    }

    // MARK: The verb

    /// The verb goes by the day: once a source that counts what a connection carries has told of one, every line of
    /// the day is worded again by it.
    @Test func `a source that counts changes the words of the whole day`() async throws {
        let now = Demo.scenario.now
        let sampled = try Demo.activity(seenBy: .sampler).inputs(through: now)
        let counted = try #require(Demo.activity().inputs(through: now).first { input in
            if case let .connection(connection) = input {
                return connection.end != nil
            }
            return false
        })
        let clock = Base.Clock(now)
        let feed = Self.feed(.changes(coverage: .looks) { $0 > now ? sampled + [counted] : sampled }, clock)
        let before = try await Self.read(feed)
        #expect(before.lines.contains { $0.spoken.contains(" was connected to ") })
        clock.set(now.addingTimeInterval(1))
        let after = try await Self.read(feed)
        #expect(!after.lines.contains { $0.spoken.contains("connected to ") })
        #expect(after.lines.contains { $0.spoken.contains(" talked to 2 addresses.") })
        // Set back, the day is another book, and a day of looks again: each line as it was, under another number.
        clock.set(now)
        let again = try await Self.read(feed)
        #expect(again.lines.map(\.spoken) == before.lines.map(\.spoken))
        #expect(again.lines.map(\.time) == before.lines.map(\.time) && again.notes == before.notes)
        #expect(Set(again.lines.map(\.rowID)).isDisjoint(with: (before.lines + after.lines).map(\.rowID)))
    }

    /// The words of the sessions' starts at a depth: the lines at 1×, each row's phrase and its strip's sentence at 4×.
    static func starts(_ feed: ActivityFeed, _ depth: Depth) async throws -> [String] {
        let timeline = try await read(feed, depth: depth)
        let rows = timeline.rows.flatMap { [$0.what.spoken, $0.detail.sentence.spoken] }
        return (timeline.lines.map(\.spoken) + rows).filter { $0.contains("tarted") }
    }

    /// A session's start goes by the day as every line does, so that nothing is said to work on a day of looks: not
    /// before the first look, nor before anything connected, but only once a source that counts has told of a
    /// connection. Those already worded are worded again.
    @Test func `a session's start says no more than the day's other lines, at both depths`() async throws {
        let now = Demo.scenario.now
        let day = try Demo.activity()
        let looked = try #require(LookedOnly(from: Demo.scenario.dayStart, to: nil, interval: .seconds(5)))
        let looks = BurstGrouper.Input.lookedOnly(looked)
        let seen = try [looks] + Demo.activity(seenBy: .sampler).inputs(through: now)
        let inputs = [[], [looks], seen, seen + day.inputs(through: now)]
        let clock = Base.Clock(now)
        let feed = Self.feed(
            .changes(
                coverage: .looks,
                begun: { _ in day.sessionStarts(through: now) },
                { inputs[Int($0.timeIntervalSince(now))] }
            ),
            clock
        )
        for (depth, count) in [(Depth.glance, 3), (.detail, 6)] {
            var words: [[String]] = []
            for second in inputs.indices {
                clock.set(now.addingTimeInterval(Double(second)))
                try await words.append(Self.starts(feed, depth))
            }
            // Before the first look, looked at with nothing found, a day of looks, and once a source of it counts.
            #expect(words[3].count == count && words[3].allSatisfy { $0.contains("tarted working in ") })
            let said = words[3].map { $0.replacing(" working in ", with: " in ") }
            #expect(words[0] == said && words[1] == said && words[2] == said)
        }
    }
}
