// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// The 1× timeline's lines for events that are not connections, as the feed makes them from the sample day (B3;
/// views.md §13.13): each session's start and the read of the credentials file, in the words the 4× table's strip says,
/// under the identity its row has, made once for both depths, and with nothing changed in the connections' own lines.
/// `ActivityDemoTests` holds the guide's sentences and their order.
@Suite(.hangCeiling)
@MainActor
struct ActivityEventLineFeedTests {
    typealias Demo = ActivityDemoTests
    typealias Rows = ActivityEventRowFeedTests

    static func glance(_ feed: ActivityFeed) async throws -> ActivityTimeline {
        try await Rows.table(feed, depth: .glance)
    }

    /// The lines of the events: those with an event's identity, which no burst has.
    static func events(_ timeline: ActivityTimeline) -> [ActivityLine] {
        timeline.lines.filter { $0.id.rawValue >= ActivityWording.firstEventIdentity }
    }

    // MARK: The lines

    /// As B3 draws them: the agent's mark, the sentence, and the time ("22 min ago" within the hour, the clock time
    /// before), with no lead word, since nothing about them was new, held or stopped.
    @Test func `each session start and the read of the credentials file is a line, newest first`() async throws {
        let timeline = try await Self.glance(Rows.feed())
        let events = Self.events(timeline)
        let printed = events.map {
            $0.shownTime(now: timeline.now, formatter: Demo.formatter) + " | " + String($0.text.characters)
        }
        #expect(printed == [
            "22 min ago | Claude Code read your AWS credentials file.",
            "50 min ago | Claude Code started working in acme-api.",
            "08:47 | Cursor started working in storefront-web.",
            "08:05 | Codex started working in infra-scripts.",
        ])
        #expect(events.allSatisfy { $0.actor == .agent && $0.notice == nil && !$0.hasLead })
        #expect(timeline.rows.isEmpty, "rows are the table's, at 4×")
        let order = timeline.lines.map { ($0.time, $0.id) }
        #expect(zip(order, order.dropFirst()).allSatisfy { $0 > $1 }, "among the connections, newest first")
    }

    @Test func `the connections' lines are the same with the events and without`() async throws {
        let with = try await Self.glance(Rows.feed())
        let without = try await Self.glance(Rows.feed(reads: false, starts: false))
        #expect(with.lines.filter { $0.id.rawValue < ActivityWording.firstEventIdentity } == without.lines)
        #expect(with.lines.count == without.lines.count + 4)
        #expect(with.gaps == without.gaps)
    }

    /// Names are drawn from their places, never found: the agent's and the project's, and no part of the thing read,
    /// which is Sight's own word for a kind of file.
    @Test func `the names of an event's line are drawn from their places`() async throws {
        let events = try await Self.events(Self.glance(Rows.feed()))
        let names = events.map { line in
            line.text.runs.compactMap { run in
                run[ActivityNameRun.self] == nil ? nil : String(line.text[run.range].characters)
            }
        }
        #expect(names == [
            ["Claude Code"], ["Claude Code", "acme-api"], ["Cursor", "storefront-web"], ["Codex", "infra-scripts"],
        ])
    }

    /// VoiceOver reads the sentence, then the time, as for any line.
    @Test func `an event's line reads its sentence and its time`() async throws {
        let timeline = try await Self.glance(Rows.feed())
        let read = try #require(Self.events(timeline).first)
        let spoken = ActivitySpoken.line(read, now: timeline.now, formatter: Demo.formatter)
        #expect(spoken.label == "Claude Code read your AWS credentials file.")
        #expect(spoken.value == "22 min ago")
    }

    // MARK: One event at both depths

    /// The line at 1× is the sentence the row's strip says at 4×: its words, its mark, its time and its identity.
    @Test func `an event's line is its row's sentence, under one identity`() async throws {
        let feed = try Rows.feed()
        let lines = try await Self.events(Self.glance(feed))
        let rows = try await Rows.events(Rows.table(feed))
        #expect(lines.count == 4)
        #expect(lines == rows.map(\.detail.sentence))
        #expect(lines.map(\.id) == rows.map(\.id))
        #expect(lines.map(\.time) == rows.map(\.time))
    }

    @Test func `an event is made once for both depths, and again only when it changes`() async throws {
        let moment = Demo.scenario.now
        let activity = try Demo.activity()
        let flag = Flag()
        let first = try #require(activity.sessionStarts(through: moment).first)
        let changed = try SessionStart(
            subject: first.subject, project: .known(ObservedString("other-api")), start: first.start
        )
        let feed = ActivityFeed(
            source: ActivitySource(
                inputs: { activity.inputs(through: $0) },
                sessionStarts: { now in
                    activity.sessionStarts(through: now).map { flag.isSet && $0 == first ? changed : $0 }
                },
                sensitiveReads: { activity.sensitiveReads(through: $0) }
            ),
            context: Demo.context,
            now: { moment }
        )
        let before = try await Self.events(Self.glance(feed))
        #expect(feed.eventsWorded == 4)
        _ = try await Rows.table(feed)
        _ = try await Self.glance(feed)
        feed.refresh()
        await feed.settle()
        #expect(feed.eventsWorded == 4, "neither the other depth nor another read makes one again")
        flag.set()
        feed.refresh()
        await feed.settle()
        #expect(feed.eventsWorded == 5, "the session start that changed, alone")
        let after = try Self.events(#require(ActivityTableFeedTests.timeline(feed)))
        #expect(after.map(\.id) == before.map(\.id), "under its own identity")
        #expect(after.last?.spoken == "Codex started working in other-api.")
    }

    /// Two events a source gives twice are two lines, each with an identity of its own, so neither is lost.
    @Test func `the same read twice is two lines with two identities`() async throws {
        let timeline = try await Self.glance(ActivityEventIdentityTests.feed(reads: { $0 + $0 }))
        let reads = timeline.lines.filter { $0.spoken == "Claude Code read your AWS credentials file." }
        #expect(reads.count == 2)
        #expect(Set(timeline.lines.map(\.id)).count == timeline.lines.count, "every line has an identity of its own")
    }

    // MARK: When they are there

    /// An event is a line from its own instant on, and leaves with a clock set back before it.
    @Test func `a line comes at its event's instant, and goes when the clock is set back`() async throws {
        let read = Demo.scenario.dayStart.addingTimeInterval(9 * 3600 + 39 * 60 + 55)
        let clock = ActivityFeedTests.Clock(read.addingTimeInterval(-1))
        let feed = try Rows.feed(clock: clock)
        func sentences() async throws -> [String] {
            feed.refresh()
            await feed.settle()
            return try Self.events(#require(ActivityTableFeedTests.timeline(feed))).map(\.spoken)
        }
        _ = try await Self.glance(feed)
        let starts = [
            "Claude Code started working in acme-api.", "Cursor started working in storefront-web.",
            "Codex started working in infra-scripts.",
        ]
        #expect(try await sentences() == starts)
        clock.set(read)
        #expect(try await sentences() == ["Claude Code read your AWS credentials file."] + starts)
        clock.set(Demo.scenario.dayStart.addingTimeInterval(9 * 3600))
        #expect(try await sentences() == Array(starts.dropFirst()))
    }

    @Test func `a source that gives no starts and no reads gives no event lines`() async throws {
        #expect(try await Self.events(Self.glance(Rows.feed(reads: false, starts: false))).isEmpty)
        #expect(try await Self.events(Self.glance(Rows.feed(reads: false))).count == 3)
        #expect(try await Self.events(Self.glance(Rows.feed(starts: false))).count == 1)
    }

    /// Under All an event counts, as at 4×, and under the other chips it neither counts nor shows.
    @Test func `the chips count the lines of events under All only`() async throws {
        let with = try await Self.glance(Rows.feed())
        let without = try await Self.glance(Rows.feed(reads: false, starts: false))
        #expect(with.counts[.all] == (without.counts[.all] ?? 0) + 4)
        for filter in [ActivityFilter.new, .heldAndStopped] {
            #expect(with.counts[filter] == without.counts[filter], "\(filter)")
            #expect(with.entries(filter) == without.entries(filter), "\(filter)")
        }
    }

    /// A session that started and has talked to nothing yet is something that happened today, so the section does not
    /// say that nothing did.
    @Test func `a day with a session's start and no connection is not empty`() async throws {
        let activity = try Demo.activity()
        let moment = Demo.scenario.now
        let feed = ActivityFeed(
            source: ActivitySource(inputs: { _ in [] }, sessionStarts: { activity.sessionStarts(through: $0) }),
            context: Demo.context,
            now: { moment }
        )
        let timeline = try await Self.glance(feed)
        #expect(!timeline.isEmpty)
        #expect(timeline.lines.map(\.spoken).first == "Claude Code started in acme-api.")
    }

    /// 16× has no words for them as lines: it is worded as lines only until its table is built (P9), and the window
    /// never asks for it.
    @Test func `at 16× the events are not lines`() async throws {
        let feed = try Rows.feed()
        let inspected = try await Rows.table(feed, depth: .inspect)
        #expect(!inspected.lines.isEmpty && Self.events(inspected).isEmpty)
        #expect(feed.eventsWorded == 0)
    }
}
