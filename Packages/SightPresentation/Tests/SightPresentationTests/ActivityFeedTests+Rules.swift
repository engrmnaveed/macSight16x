// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

/// The feed's rules that the review of B3's fourth piece walked through (views.md §13.8): the tick follows whether
/// Activity can be seen and catches up once; Offline is kept while lines are worded again and is never claimed with no
/// reading; only the connection stream's gaps are drawn, once they have ended, and their words are made again on
/// another day; the lead is the styled reading's own.
extension ActivityFeedTests {
    /// A source of one gap in a stream and the watermark, with no connection.
    static func source(_ gaps: [StreamGap]) -> ActivitySource {
        ActivitySource { moment in gaps.map(BurstGrouper.Input.gap) + [.watermark(DemoActivity.watermark(at: moment))] }
    }

    static func gaps(_ feed: ActivityFeed) -> [ActivityGapLine] {
        guard case let .timeline(timeline) = feed.page else {
            Issue.record("no timeline")
            return []
        }
        return timeline.gaps
    }

    /// Hidden, the tick reads and words nothing; seen again, one read catches up on what changed (F4).
    @Test func `the tick reads nothing while Activity cannot be seen, and catches up once`() async throws {
        let clock = Clock(Self.scenario.now)
        let feed = try Self.feed(clock)
        feed.setShown(true)
        await feed.settle()
        #expect(feed.isShown && feed.reads == 1)
        let worded = feed.burstsWorded
        feed.setShown(false)
        #expect(!feed.isShown, "the view stops ticking")
        for minutes in 1 ... 3 {
            clock.set(Self.scenario.now.addingTimeInterval(Double(minutes) * 60))
            feed.refresh()
        }
        await feed.settle()
        #expect(feed.reads == 1 && feed.burstsWorded == worded, "nothing read or worded while hidden")
        feed.setShown(true)
        await feed.settle()
        #expect(feed.reads == 2, "one read on coming into sight")
        guard case let .timeline(timeline) = feed.page else {
            Issue.record("no timeline")
            return
        }
        #expect(timeline.now == clock.now)
        #expect(try Self.seen(feed) == Self.whole(at: clock.now, depth: .glance))
    }

    /// Activity can be seen under the rule System's page follows: each thing that hides the window hides it (F4).
    @Test(arguments: SystemPresenceTests.Hider.allCases)
    func `whatever hides the window hides Activity`(hider: SystemPresenceTests.Hider) {
        var presence = SystemPresence(windowIsOpen: true, section: .activity)
        #expect(presence.canBeSeen(.activity) && presence.page == nil)
        hider.apply(true, to: &presence)
        #expect(!presence.canBeSeen(.activity))
        hider.apply(false, to: &presence)
        #expect(presence.canBeSeen(.activity))
        presence.section = .system
        #expect(!presence.canBeSeen(.activity))
    }

    /// A first contact reads the same at any later moment, open or not, so the tick never words it again (M6). With
    /// nothing new in the stream and the watermark five seconds on, the sample day as it is words its three lines
    /// that read against the time again; with every connection made a first contact, it words nothing again. The
    /// browser's stay as they are, since none is worked out for a destination that is not kept; none of them is open.
    @Test func `a first contact is never worded again for the time`() async throws {
        let activity = try Self.activity()
        let changes = activity.inputs(through: Self.scenario.now).filter {
            if case .watermark = $0 {
                false
            } else {
                true
            }
        }
        let first = try ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true))
        let firsts = try changes.map { input -> BurstGrouper.Input in
            guard case let .connection(record) = input, record.destination.naming != .notKept else { return input }
            return try .connection(ConnectionActivity(
                id: record.id, subject: record.subject, tool: record.tool, destination: record.destination,
                remote: record.remote, direction: record.direction, bytes: record.bytes, firstSeen: record.firstSeen,
                firstSeenIsStart: record.firstSeenIsStart, lastSeen: record.lastSeen, end: record.end,
                firstContact: first, verdict: record.verdict, reason: record.reason, hold: record.hold,
                coverage: record.coverage, interval: record.interval
            ))
        }
        for (inputs, expected) in [(changes, 3), (firsts, 0)] {
            let clock = Clock(Self.scenario.now)
            let feed = ActivityFeed(
                source: ActivitySource { inputs + [.watermark(DemoActivity.watermark(at: $0))] },
                context: Self.context,
                now: { clock.now }
            )
            feed.setShown(true)
            await feed.settle()
            let worded = feed.burstsWorded
            clock.set(Self.scenario.now.addingTimeInterval(5))
            feed.refresh()
            await feed.settle()
            #expect(feed.burstsWorded - worded == expected, "\(expected == 0 ? "first contacts" : "the day")")
        }
    }

    /// The Offline banner stays through the tick's re-wording (M10).
    @Test func `offline is kept while lines are worded again`() async throws {
        let activity = try Self.activity()
        let clock = Clock(Self.scenario.now)
        let feed = ActivityFeed(
            source: ActivitySource { activity.inputs(through: $0) },
            context: Self.context,
            connectivity: ActivityConnectivity { _ in true },
            now: { clock.now }
        )
        feed.setShown(true)
        await feed.settle()
        for minutes in 1 ... 2 {
            clock.set(Self.scenario.now.addingTimeInterval(Double(minutes) * 60))
            feed.refresh()
            await feed.settle()
            guard case let .timeline(timeline) = feed.page else {
                Issue.record("no timeline")
                return
            }
            #expect(timeline.isOffline, "\(minutes) min later")
            #expect(timeline.now == clock.now)
        }
    }

    /// Offline only when the newest recent reading of the network path says not connected: no source, or a source
    /// with no reading, claims nothing (M17).
    @Test func `offline is never claimed with no reading`() async {
        let moment = Date(timeIntervalSinceReferenceDate: 800_000_000)
        #expect(await ActivityConnectivity.vitals(ScriptedProvider(table: [:])).isOffline(moment) == false)
        let provider = ScriptedProvider()
        let connectivity = ActivityConnectivity.vitals(provider)
        #expect(await connectivity.isOffline(moment) == false, "a source with no reading")
        for (state, offline) in [(NetworkConnectivity.connected, false), (.notConnected, true)] {
            await provider.record(MetricSample(source: NetworkMetrics.source, time: moment, readings: [
                MetricID(NetworkMetrics.connectivity): .known(Double(state.rawValue)),
            ]))
            #expect(await connectivity.isOffline(moment.addingTimeInterval(0.5)) == offline)
        }
    }

    /// Only the connection stream's gaps are drawn: the process stream's say nothing of connections (M11). A gap is
    /// drawn once it has ended, never ahead of the clock (F5).
    @Test func `only the connection stream's ended gaps are drawn`() async throws {
        let now = Self.scenario.now
        let processes = try StreamGap(
            stream: .processes,
            gap: #require(ObservationGap(
                from: now.addingTimeInterval(-900), to: now.addingTimeInterval(-600), reason: .fellBehind
            ))
        )
        let ahead = try StreamGap(
            stream: .connections,
            gap: #require(ObservationGap(
                from: now.addingTimeInterval(-120), to: now.addingTimeInterval(120), reason: .fellBehind
            ))
        )
        let clock = Clock(now)
        let feed = ActivityFeed(source: Self.source([processes, ahead]), context: Self.context, now: { clock.now })
        feed.setShown(true)
        await feed.settle()
        #expect(Self.gaps(feed).isEmpty, "a process gap, and a gap that ends ahead of now")
        clock.set(now.addingTimeInterval(120))
        feed.refresh()
        await feed.settle()
        #expect(Self.gaps(feed).map(\.from) == [ahead.gap.from], "drawn from its end")
    }

    /// A gap's line is made once while its words read the same, and again on another day, which names its start's day
    /// differently, or in another time zone or calendar (F5, F7).
    @Test func `a gap's line is made again on another day`() async throws {
        let now = Self.scenario.now
        let day = Self.formatter.calendar.startOfDay(for: now)
        let gap = try StreamGap(
            stream: .connections,
            gap: #require(ObservationGap(
                from: day.addingTimeInterval(-6 * 3600), to: day.addingTimeInterval(9 * 3600), reason: .fellBehind
            ))
        )
        let clock = Clock(now)
        let feed = ActivityFeed(source: Self.source([gap]), context: Self.context, now: { clock.now })
        feed.setShown(true)
        await feed.settle()
        let first = try #require(Self.gaps(feed).first)
        #expect(first.text == "Sight may have missed connections from yesterday at 6:00\u{202F}PM to 9:00\u{202F}AM.")
        clock.set(now.addingTimeInterval(60))
        feed.refresh()
        await feed.settle()
        #expect(Self.gaps(feed).first?.text == first.text)
        clock.set(now.addingTimeInterval(86400))
        feed.refresh()
        await feed.settle()
        let next = try #require(Self.gaps(feed).first)
        #expect(!next.text.contains("yesterday"), "the start is two days back: \(next.text)")
        let tokyo = SightFormatter(
            locale: Self.formatter.locale, calendar: Self.formatter.calendar,
            timeZone: TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        )
        let buddhist = SightFormatter(
            locale: Self.formatter.locale, calendar: Calendar(identifier: .buddhist), timeZone: Self.formatter.timeZone
        )
        let words = ActivityWording.GapWords(at: now, formatter: Self.formatter)
        #expect(words == ActivityWording.GapWords(at: now.addingTimeInterval(60), formatter: Self.formatter))
        #expect(words != ActivityWording.GapWords(at: now, formatter: tokyo))
        #expect(words != ActivityWording.GapWords(at: now, formatter: buddhist))
        let british = SightFormatter(
            locale: Locale(identifier: "en_GB"), calendar: Self.formatter.calendar, timeZone: Self.formatter.timeZone
        )
        var clock24 = Locale.Components(locale: Self.formatter.locale)
        clock24.hourCycle = .zeroToTwentyThree
        let twentyFour = SightFormatter(
            locale: Locale(components: clock24), calendar: Self.formatter.calendar, timeZone: Self.formatter.timeZone
        )
        #expect(Self.formatter.locale.hourCycle != twentyFour.locale.hourCycle)
        #expect(words != ActivityWording.GapWords(at: now, formatter: british))
        #expect(words != ActivityWording.GapWords(at: now, formatter: twentyFour))
    }

    /// The lead is the styled reading's own, never found in the text: a line given a notice whose sentence has no lead
    /// draws none, though a colon stands before its first name and a name holds one; a line with a lead draws exactly
    /// it, though a name holds a colon (M1).
    @Test func `the lead comes from the styled reading alone`() {
        let marked = "On screen: \u{E100}Held: Zed\u{E000} talked to \u{E101}GitHub\u{E000}."
        let plain = ActivityLine(
            id: .init(1), actor: .agent, sentence: Sentence(body: marked), time: Self.scenario.now, notice: .held
        )
        #expect(!plain.hasLead)
        #expect(plain.text.runs.allSatisfy { $0[ActivityLeadRun.self] == nil })
        let sentence = Sentence(lead: "New:", body: "\u{E100}Zed: Pro\u{E000} talked to GitHub.")
        let led = ActivityLine(id: .init(2), actor: .agent, sentence: sentence, time: Self.scenario.now, notice: .new)
        #expect(led.hasLead)
        let leads = led.text.runs.filter { $0[ActivityLeadRun.self] != nil }.map {
            String(led.text[$0.range].characters)
        }
        #expect(leads == ["New:"])
    }
}
