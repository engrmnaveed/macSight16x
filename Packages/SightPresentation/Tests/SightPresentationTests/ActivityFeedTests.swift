// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightCore
import SightDemo
import SightExplain
import SightNet
@testable import SightPresentation
import SightUI
import Synchronization
import Testing

/// The Activity feed over demo mode's sample day (views.md §13.5; check 5 of M2-11's plan): it gives the whole day's
/// lines in `ConnectionTimeline`'s order, words each burst once per depth and never again while it is unchanged, reads
/// nothing while hidden, and shows the Unavailable state with no source.
///
/// The sample day is read with the bundled public suffix list, read from this checkout as the app reads it from its
/// resources, so its services are named and the day has joined lines at 1×; and with no registry, so its agents are
/// named as observed, which changes no rule held here. The sample day has one joined line at 1×, OpenClaw's 03:10 check
/// of Gmail and Telegram (P3), so the whole day read here holds a join too; `ActivityRunTests` holds the rest of the
/// joins, and `ActivityDemoTests` the day as the guide prints it.
@Suite(.hangCeiling)
@MainActor
struct ActivityFeedTests {
    nonisolated static let formatter = SightFormatter(
        locale: Locale(identifier: "en_US_POSIX"),
        calendar: Calendar(identifier: .gregorian),
        timeZone: TimeZone(identifier: "UTC") ?? .gmt
    )
    nonisolated static let context = SentenceContext(
        reserved: .withoutRegistry,
        suffixes: PublicSuffixList(bundled: suffixList, sha256: Array(SHA256.hash(data: suffixList))),
        formatter: formatter
    )

    /// The bundled public suffix list's bytes, from this checkout.
    nonisolated static let suffixList: [UInt8] = {
        let root = URL(filePath: #filePath)
            .deletingLastPathComponent() // SightPresentationTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // SightPresentation
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // the repository
        let path = "Resources/Registry/public_suffix_list.dat"
        do {
            return try [UInt8](Data(contentsOf: root.appending(path: path)))
        } catch {
            Issue.record(error, "\(path) could not be read")
            return []
        }
    }()

    nonisolated static let scenario = DemoScenario(now: DemoScenario.sampleNow(in: TimeZone(identifier: "UTC") ?? .gmt))

    /// The demo's clock, which a test moves.
    final class Clock: Sendable {
        private let moment: Mutex<Date>

        init(_ moment: Date) {
            self.moment = Mutex(moment)
        }

        var now: Date {
            moment.withLock { $0 }
        }

        func set(_ moment: Date) {
            self.moment.withLock { $0 = moment }
        }
    }

    static func activity() throws -> DemoActivity {
        try DemoActivity(scenario: scenario, suffixes: context.suffixes, registry: nil)
    }

    static func feed(_ clock: Clock = Clock(scenario.now)) throws -> ActivityFeed {
        try ActivityFeed.of(.sampleDay(activity(), hasStarts: false), now: { clock.now })
    }

    /// A line as compared: its identity, its time, both readings, its notice, and whether its lead is drawn.
    struct Seen: Equatable {
        var id: UInt64
        let time: Date
        let text: String
        let spoken: String
        let notice: ActivityLine.Notice?
        let hasLead: Bool

        /// The same with no identity: what it says, whichever burst says it.
        var numbered: Seen {
            var line = self
            line.id = 0
            return line
        }
    }

    static func seen(_ feed: ActivityFeed) throws -> [Seen] {
        guard case let .timeline(timeline) = feed.page else {
            Issue.record("no timeline")
            return []
        }
        return timeline.lines.map {
            Seen(
                id: $0.id.rawValue, time: $0.time, text: String($0.text.characters), spoken: $0.spoken,
                notice: $0.notice, hasLead: $0.hasLead
            )
        }
    }

    /// The whole day's lines at a moment, worded at once as `ConnectionTimeline` words them.
    static func whole(at moment: Date, depth: Depth) throws -> [Seen] {
        let lines = try ConnectionTimeline.lines(
            of: BurstGrouper.group(activity().inputs(through: moment)),
            at: DemoActivity.watermark(at: moment),
            depth: depth,
            context: context,
            verb: .talking
        )
        return lines.map {
            Seen(
                id: $0.bursts.min()?.serial ?? 0,
                time: $0.time,
                text: $0.sentence.reading(.styled).text,
                spoken: $0.sentence.reading(.plain).text,
                notice: $0.notice.map(ActivityLine.Notice.init),
                hasLead: $0.notice != nil && $0.sentence.reading(.styled).lead != nil
            )
        }
    }

    static func burstCount(at moment: Date) throws -> Int {
        try BurstGrouper.group(activity().inputs(through: moment)).count
    }

    /// At 4× the timeline is the table's rows, one for each burst (`ActivityTableFeedTests`), and has no lines.
    @Test func `the lines are the whole day's, in the same order, at each depth`() async throws {
        let feed = try Self.feed()
        feed.setShown(true)
        for depth in [Depth.glance, .detail, .inspect, .glance] {
            feed.setDepth(depth)
            await feed.settle()
            let seen = try Self.seen(feed)
            guard case let .timeline(timeline) = feed.page else { return }
            if depth == .detail {
                #expect(seen.isEmpty && timeline.rows.count > 100)
            } else {
                #expect(try seen == (Self.whole(at: Self.scenario.now, depth: depth)), "\(depth)")
                #expect(seen.count > 100 && timeline.rows.isEmpty)
            }
            #expect(timeline.depth == depth)
            #expect(timeline.now == Self.scenario.now)
        }
    }

    @Test func `the same bursts read again are worded no more and published no more`() async throws {
        let feed = try Self.feed()
        feed.setShown(true)
        await feed.settle()
        let bursts = try Self.burstCount(at: Self.scenario.now)
        #expect(feed.burstsWorded == bursts)
        #expect(feed.published == 1)
        for _ in 0 ..< 2 {
            feed.refresh()
            await feed.settle()
            feed.setShown(false)
            feed.setShown(true)
            await feed.settle()
        }
        #expect(feed.finished == 5)
        #expect(feed.burstsWorded == bursts)
        #expect(feed.published == 1)
    }

    /// A change of depth words each burst once at the new depth; coming back to a depth already worded words none.
    @Test func `a depth change words each burst shown once`() async throws {
        let feed = try Self.feed()
        let bursts = try Self.burstCount(at: Self.scenario.now)
        feed.setShown(true)
        await feed.settle()
        feed.setDepth(.detail)
        await feed.settle()
        #expect(feed.burstsWorded == 2 * bursts)
        feed.setDepth(.glance)
        await feed.settle()
        #expect(feed.burstsWorded == 2 * bursts)
        #expect(feed.published == 3)
    }

    /// Read at 09:40 and then at 10:02, the grouper applies only what is new, and the lines are the day's at 10:02;
    /// with the clock set back to 09:40, it starts again, and no line has a number that another line had before.
    @Test func `a later read applies what is new, and a clock set back starts again`() async throws {
        let earlier = Self.scenario.now.addingTimeInterval(-22 * 60)
        let clock = Clock(earlier)
        let feed = try Self.feed(clock)
        feed.setShown(true)
        await feed.settle()
        let first = try Self.seen(feed)
        #expect(try first == Self.whole(at: earlier, depth: .glance))
        clock.set(Self.scenario.now)
        feed.refresh()
        await feed.settle()
        let later = try Self.seen(feed)
        #expect(try later == Self.whole(at: Self.scenario.now, depth: .glance))
        clock.set(earlier)
        feed.refresh()
        await feed.settle()
        let again = try Self.seen(feed)
        #expect(again.map(\.numbered) == first.map(\.numbered))
        let numbers = try UInt64(Self.burstCount(at: Self.scenario.now))
        #expect(again.map(\.id) == first.map { $0.id + numbers }, "numbered on from the last burst there was")
        #expect(Set(again.map(\.id)).isDisjoint(with: later.map(\.id)))
    }

    @Test func `nothing is read while Activity cannot be seen`() async throws {
        let feed = try Self.feed()
        feed.setDepth(.detail)
        feed.refresh()
        await feed.settle()
        #expect(feed.page == nil)
        #expect(feed.started == 0)
        feed.setShown(true)
        await feed.settle()
        guard case let .timeline(timeline) = feed.page else {
            Issue.record("no timeline")
            return
        }
        #expect(timeline.depth == .detail)
    }

    /// Two changes in a row publish the last one only, and the two before it are not even started.
    @Test func `a read made stale by a later one publishes nothing`() async throws {
        let feed = try Self.feed()
        feed.setShown(true)
        feed.setDepth(.inspect)
        feed.setDepth(.detail)
        await feed.settle()
        #expect(feed.started == 1)
        #expect(feed.published == 1)
        guard case let .timeline(timeline) = feed.page else {
            Issue.record("no timeline")
            return
        }
        #expect(timeline.depth == .detail)
    }

    @Test func `closed, it publishes nothing more`() async throws {
        let feed = try Self.feed()
        feed.setShown(true)
        feed.close()
        await feed.settle()
        #expect(feed.page == nil)
        feed.setShown(true)
        await feed.settle()
        #expect(feed.page == nil)
    }

    /// With no source of connections, Activity is Unavailable at once and reads nothing.
    @Test func `with no source it is Unavailable and reads nothing`() async {
        let made = ActivityFeed(source: nil, context: Self.context, refresh: .everyMinute, now: { .now })
        for feed in [made, ActivityFeed.unavailable()] {
            #expect(feed.page == .unavailable("Connections aren't visible yet."))
            feed.setShown(true)
            feed.setDepth(.detail)
            await feed.settle()
            #expect(feed.page == .unavailable("Connections aren't visible yet."))
            #expect(feed.started == 0 && !feed.isRefreshing, "nothing ticks for a page that no read can change")
        }
    }
}
