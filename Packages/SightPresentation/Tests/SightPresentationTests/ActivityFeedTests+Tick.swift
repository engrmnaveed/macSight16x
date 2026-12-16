// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// The feed over the sample day, for what B3's fourth piece added (views.md §13.8): the minute tick words again only
/// what reads against the time, and a talking line keeps its place; the gap is a line; the Offline banner follows the
/// network path; each line carries its notice and its lead.
extension ActivityFeedTests {
    /// The minute tick (binding 5): a minute later, only the lines that read against the time ("is talking to", "was
    /// last seen …") and the bursts that changed are worded again, never a whole run for one open burst in it; the
    /// lines are still the whole day's. Which lines read against the time is said from their words
    /// (`readsAgainstTime(_:)`), not from the rule under test: from 10:02 to 10:03 the sample day has three, and
    /// nothing else in its stream changes but those bursts, so three bursts are worded again.
    @Test func `the minute tick re-words only the lines that read against the time`() async throws {
        let later = Self.scenario.now.addingTimeInterval(60)
        let clock = Clock(Self.scenario.now)
        let feed = try Self.feed(clock)
        feed.setShown(true)
        await feed.settle()
        let first = feed.burstsWorded
        let activity = try Self.activity()
        let before = BurstGrouper.group(activity.inputs(through: Self.scenario.now))
        let after = BurstGrouper.group(activity.inputs(through: later))
        let timed = try Self.whole(at: later, depth: .glance).filter(Self.readsAgainstTime)
        #expect(timed.count == 3, "the sample day at 10:03 has three lines that read against the time")
        #expect(after.count == before.count, "no burst opens or closes from 10:02 to 10:03")
        // The rule P2 had: every burst of a run with one still open was worded again.
        let wholeRuns = ActivityWording.runs(of: after).filter { run in run.contains { !$0.isClosed } }
            .reduce(0) { $0 + $1.count }
        clock.set(later)
        feed.refresh()
        await feed.settle()
        #expect(feed.burstsWorded - first == timed.count)
        #expect(timed.count < wholeRuns, "fewer than whole runs")
        #expect(try Self.seen(feed) == Self.whole(at: later, depth: .glance))
    }

    /// Whether a line reads against the time, said from its words, not from the rule under test: it says someone "is
    /// talking to" or "was last seen talking to" someone, and is not a first contact ("New:").
    static func readsAgainstTime(_ line: Seen) -> Bool {
        line.notice != .new
            && (line.spoken.contains(" is talking to ") || line.spoken.contains(" was last seen talking to "))
    }

    /// With nothing new in the stream, a tick moves only the watermark: no line moves, and only the lines that read
    /// against the time are worded again (decision #72: a talking line keeps its place).
    @Test func `a talking line keeps its place through the tick`() async throws {
        let activity = try Self.activity()
        let changes = activity.inputs(through: Self.scenario.now).filter {
            if case .watermark = $0 {
                return false
            }
            return true
        }
        let clock = Clock(Self.scenario.now)
        let feed = ActivityFeed(
            source: ActivitySource { changes + [.watermark(DemoActivity.watermark(at: $0))] },
            context: Self.context,
            now: { clock.now }
        )
        feed.setShown(true)
        await feed.settle()
        let before = try Self.seen(feed)
        let first = feed.burstsWorded
        let talking = before.firstIndex { $0.spoken.contains(" is talking to ") }
        #expect(talking != nil, "the sample day at 10:02 has a talking line")
        for minutes in 1 ... 3 {
            clock.set(Self.scenario.now.addingTimeInterval(Double(minutes) * 60))
            feed.refresh()
            await feed.settle()
            let after = try Self.seen(feed)
            #expect(after.map(\.id) == before.map(\.id), "\(minutes) min later")
            #expect(after.map(\.time) == before.map(\.time), "\(minutes) min later")
        }
        let bursts = BurstGrouper.group(changes + [.watermark(DemoActivity.watermark(at: clock.now))])
        let timed = bursts.filter(ActivityWording.readsAgainstTime).count
        #expect(timed > 0)
        #expect(feed.burstsWorded - first <= 3 * timed + bursts.filter { !$0.isClosed }.count)
    }

    /// The time Sight was not running is a line of its own from when the store adds it (07:41); the line is made once.
    @Test func `the gap is a line of the timeline`() async throws {
        let clock = Clock(Self.scenario.now.addingTimeInterval(-3 * 3600))
        let feed = try Self.feed(clock)
        feed.setShown(true)
        await feed.settle()
        guard case let .timeline(early) = feed.page else {
            Issue.record("no timeline")
            return
        }
        #expect(early.gaps.isEmpty, "07:02 is before Sight was running again")
        clock.set(Self.scenario.now)
        feed.refresh()
        await feed.settle()
        guard case let .timeline(timeline) = feed.page else {
            Issue.record("no timeline")
            return
        }
        #expect(timeline.gaps.count == 1)
        let gap = try #require(timeline.gaps.first)
        #expect(gap.gap.reason == .notRunning)
        #expect(gap.text == "Sight wasn't running from 3:25\u{202F}AM to 7:41\u{202F}AM.")
        #expect(timeline.lines.allSatisfy { $0.time <= gap.gap.from || $0.time >= gap.gap.to })
    }

    /// The Offline banner follows the network path's state, read with each page; with no reading it claims nothing.
    @Test func `offline follows the network path`() async throws {
        let activity = try Self.activity()
        for offline in [true, false] {
            let feed = ActivityFeed(
                source: ActivitySource { activity.inputs(through: $0) },
                context: Self.context,
                connectivity: ActivityConnectivity { _ in offline },
                now: { Self.scenario.now }
            )
            feed.setShown(true)
            await feed.settle()
            guard case let .timeline(timeline) = feed.page else {
                Issue.record("no timeline")
                return
            }
            #expect(timeline.isOffline == offline)
        }
        let feed = try Self.feed()
        feed.setShown(true)
        await feed.settle()
        guard case let .timeline(timeline) = feed.page else { return }
        #expect(!timeline.isOffline)
    }

    /// Each line's notice is the timeline's, and its lead word is the styled reading's, drawn as the first run in a
    /// color of its own; the chips' counts are the notices'.
    @Test func `lines carry their notice and their lead`() async throws {
        let feed = try Self.feed()
        feed.setShown(true)
        await feed.settle()
        guard case let .timeline(timeline) = feed.page else {
            Issue.record("no timeline")
            return
        }
        let leads = timeline.lines.filter(\.hasLead)
        #expect(leads.contains { $0.notice == .new } && leads.contains { $0.notice == .stopped })
        for line in leads {
            guard let run = line.text.runs.first else { continue }
            #expect(run.foregroundColor != nil)
            #expect(["New:", "Held:", "Stopped:"].contains(String(line.text[run.range].characters)))
        }
        for line in timeline.lines where !line.hasLead {
            #expect(line.text.runs.allSatisfy { $0.foregroundColor == nil })
        }
    }
}
