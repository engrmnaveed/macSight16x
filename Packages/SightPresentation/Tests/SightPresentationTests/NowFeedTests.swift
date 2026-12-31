// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

/// What the Now section shows on each kind of day (B1; views.md §16.5), as a person reads it: the sample day, the same
/// day only looked at, offline, behind, with nothing yet, never read, and in live mode, where no day is read.
@Suite(.hangCeiling)
@MainActor
struct NowFeedTests {
    typealias Stage = NowStage

    static let live = GlanceStatus(sentence: "Vitals are live.", detail: nil)
    static let looks = ActivitySampledDayTests.looks

    static func behind(_ time: String) -> String {
        "Sight has read connections only through \(time), so any made since then may not be counted."
    }

    // MARK: The sample day

    /// B1 at 10:02, after a look at 09:43, but that its second row is Cursor's: the day has Claude Code's session in
    /// storefront-web there, and Cursor, an app, has lines and no row (M2-41).
    @Test func `the sample day is B1's`() async throws {
        let stage = try Stage(source: Stage.source(seenBy: .everything))
        await stage.connect(.connected)
        await stage.show()
        #expect(stage.feed.page.status == GlanceStatus(
            sentence: "All quiet.", detail: "2 agents are working. Nothing new since 09:40."
        ))
        let day = try stage.day()
        #expect(day.actors.heading == .workingNow && day.actors.more == nil && day.notice == nil)
        #expect(try stage.rows() == [
            "Claude Code | acme-api | 50 min | Talking to Anthropic. | 14 services, 2 new",
            "Claude Code | storefront-web | 1 h 15 min | Talking to Anthropic. | 5 services",
            "OpenClaw | Always on · 19 days | Talking to Telegram. | Today: at least 9 services",
        ])
        #expect(day.lines?.heading == .sinceYouLooked)
        #expect(try stage.lines() == [
            "10:01 Claude Code is talking to Anthropic.",
            "10:00 Claude Code is talking to Anthropic.",
            "09:58 Cursor received 4.1 MB from GitHub.",
            "09:58 Claude Code sent 1.3 KB to a program on this Mac and received 11 KB.",
            "09:57 Claude Code sent 20 KB to Anthropic and received 167 KB.",
        ])
        #expect(day.lines?.entries.map(\.line?.actor) == [.agent, .agent, .other, .agent, .agent])
    }

    /// A day of looks says who runs, what each is connected to and that Sight only looks, and nothing that says that an
    /// agent works, talks or is idle, that all is quiet or since when nothing was new.
    @Test func `the same day only looked at claims no more than a look can see`() async throws {
        let stage = try Stage(isOfLooks: true, source: Stage.source(seenBy: .sampler))
        await stage.connect(.connected)
        #expect(stage.feed.page.content == .loading(.runningNow))
        await stage.show()
        #expect(stage.feed.page.status == GlanceStatus(sentence: "Vitals are live.", detail: "3 agents are running."))
        let day = try stage.day()
        #expect(day.actors.heading == .runningNow && day.notice == Self.looks)
        #expect(try stage.rows() == [
            "Codex | infra-scripts | 1 h 57 min | Running. | At least 4 addresses",
            "Claude Code | storefront-web | 1 h 15 min | Connected to 198.51.100.10. | At least 5 addresses",
            "Claude Code | acme-api | 50 min | Connected to 198.51.100.10. | At least 15 addresses",
            "OpenClaw | Always on · 19 days | Connected to 198.51.100.70. | Today: at least 9 addresses",
        ])
        #expect(try stage.lines() == [
            "10:01 Claude Code is connected to 198.51.100.10.",
            "10:00 Claude Code is connected to 198.51.100.10.",
            "09:50 Cursor was connected to 198.51.100.21.",
            "09:47 Claude Code was connected to a program on this Mac.",
            "09:45 Claude Code was connected to 198.51.100.10.",
        ])
        #expect(day.lines?.heading == .sinceYouLooked)
        let said = try stage.rows() + stage.lines()
        for word in ["orking", "alk", "dle", "quiet"] {
            #expect(!said.contains { $0.contains(word) }, "\(word)")
        }
    }

    // MARK: Offline and behind

    /// F1: an agent that needs the network waits for it. The lines are what happened, and stay.
    @Test func `offline the status says so and the agents wait`() async throws {
        let stage = try Stage(source: Stage.source(seenBy: .everything))
        await stage.connect(.connected)
        await stage.show()
        let lines = try stage.lines()
        await stage.connect(.notConnected)
        await stage.turn(at: 0)
        #expect(stage.feed.page.status?.detail?.contains("offline") == true)
        #expect(try stage.rows().allSatisfy { $0.contains("Waiting for a connection.") })
        #expect(try stage.lines() == lines && stage.feed.reads.started == 2)
    }

    /// Read less far than now, nothing here says "now", nobody is counted, and one line says how far it was read.
    @Test(arguments: [false, true])
    func `a day read too short a way says so, and nothing of now`(isLooked: Bool) async throws {
        let through = Observed.known(AgentsDay.at(9, 50))
        let given = try GlanceDay.reading(
            isLooked ? GlanceDay.looked().with { $0.inputs += LookedDay.looks } : GlanceDay.reading(),
            connectionsThrough: through
        )
        let stage = Stage(isOfLooks: isLooked, source: { Stage.given(given) })
        await stage.connect(.connected)
        await stage.show()
        let day = try stage.day()
        #expect(day.actors.heading == (isLooked ? .running : .working))
        #expect(day.notice == Self.behind("09:50") + (isLooked ? " \(Self.looks)" : ""))
        #expect(stage.feed.page.status?.detail == nil)
        #expect(stage.feed.page.status?.sentence
            == (isLooked ? "Vitals are live." : "Sight can't tell right now if all is quiet."))
        #expect(try !stage.rows().contains { $0.contains("Talking to") || $0.contains("Connected to") })
    }

    // MARK: Nothing to list

    /// It is told of every connection, and there was none. The person saw as much, so it is a look.
    @Test func `with nothing online yet it says so`() async {
        let look = NowLastLook.controlled()
        let stage = Stage(look: look, source: { Stage.given(AgentsDay.given()) })
        await stage.connect(.connected)
        await stage.show()
        #expect(stage.feed.page.content == .empty(
            "Nothing yet. Activity appears here as soon as something on your Mac goes online."
        ))
        stage.feed.setShown(false)
        #expect(look.moment == AgentsDay.now)
    }

    /// Activity has a line for a session that began and went with nothing online, so "nothing yet" would be untrue
    /// beside it.
    @Test func `a day with a line and nobody online is no empty day`() async throws {
        let activity = try ActivityDemoTests.activity()
        let empty = AgentsDay.given()
        let (reading, inputs) = (empty.reading, empty.inputs)
        let stage = Stage(source: {
            NowFeed.Source(
                AgentsSource(browsers: .sampleDay) { _ in reading },
                activity: ActivitySampledDayTests.feed(
                    .changes(begun: { activity.sessionStarts(through: $0) }, { _ in inputs })
                ),
                sinceLook: .changes { _ in inputs },
                context: ActivityDemoTests.context
            )
        })
        await stage.show()
        let day = try stage.day()
        #expect(day.actors.rows.isEmpty && day.actors.more == nil && day.notice == nil)
        #expect(try !stage.lines().isEmpty)
    }

    /// Nothing seen on a day of looks is not nothing happened. The status and the vitals stand alone, and that Sight
    /// only looks is not said of lines that are not there.
    @Test func `a day of looks with nothing seen shows nothing in between`() async throws {
        let looked = try GlanceDay.looked(AgentsDay.given()).with { $0.inputs += LookedDay.looks }
        let stage = Stage(isOfLooks: true, source: { Stage.given(looked) })
        await stage.show()
        #expect(try stage.day().isEmpty && stage.feed.page.status == Self.live)
    }

    /// Activity may know lines all the same: with no connection ever read there is no page to show them on, and no
    /// look.
    @Test(arguments: [
        (UnknownReason.notReported, "Connections aren't visible yet."),
        (.notCovered, "Connections aren't being watched right now."),
    ])
    func `connections that were never read are said to be so`(reason: UnknownReason, words: String) async throws {
        let look = NowLastLook.controlled()
        let never = try GlanceDay.reading(GlanceDay.reading(), connectionsThrough: .unknown(reason)).reading
        let whole = try Stage.sample()
        let stage = Stage(look: look, source: {
            NowFeed.Source(
                AgentsSource(browsers: .sampleDay) { _ in never }, activity: whole.activity, sinceLook: whole.sinceLook,
                context: whole.context
            )
        })
        await stage.connect(.connected)
        await stage.show()
        // Such a day would have been told of every connection, so that it is quiet can't be told, as in Glance.
        #expect(stage.feed.page == NowPage(
            status: GlanceStatus(sentence: "Sight can't tell right now if all is quiet.", detail: nil),
            content: .unavailable(words)
        ))
        stage.feed.setShown(false)
        #expect(look.moment == nil)
    }

    // MARK: Live mode

    /// The lead's gate on M2-14: in live mode no session and no stored day is read. The vitals are, each second.
    @Test(arguments: [NetworkConnectivity.connected, .notConnected])
    func `in live mode there are the vitals, and that connections aren't visible yet`(
        _ connectivity: NetworkConnectivity
    ) async {
        let look = NowLastLook.controlled()
        let stage = Stage(look: look, refresh: .whenTold, source: nil)
        let card = NowPage.Content.unavailable("Connections aren't visible yet.")
        #expect(stage.feed.page == NowPage(status: Self.live, content: card), "from the first frame on")
        await stage.connect(connectivity)
        await stage.show()
        stage.feed.dayHasNewData()
        stage.clock.set(AgentsDay.now.addingTimeInterval(600))
        await stage.connect(connectivity)
        await stage.turn(at: 600)
        #expect(stage.feed.page == NowPage(
            status: GlanceStatus(
                sentence: "Vitals are live.", detail: connectivity == .notConnected ? "This Mac is offline." : nil
            ),
            content: card
        ))
        #expect(stage.feed.vitals.tiles.map(\.kind) == [.cpu, .memory, .network, .battery])
        #expect(stage.feed.reads.started == 0 && stage.feed.vitalsBuilt == 2)
        stage.feed.close()
        #expect(look.moment == nil && stage.feed.page.content == card)
    }

    /// Demo mode's tables could be refused. Then it is as in live mode.
    @Test func `a source that cannot be had is as none`() async {
        let stage = Stage(source: { nil })
        #expect(stage.feed.page == NowPage(status: nil, content: .loading(.workingNow)))
        await stage.show()
        #expect(stage.feed.page == NowPage(
            status: Self.live, content: .unavailable("Connections aren't visible yet.")
        ))
    }
}

extension NowStage {
    /// The same, given as a feed takes it: asked for at the first showing.
    static func source(seenBy observer: DemoObserver, gate: Gate? = nil) throws -> @MainActor () -> NowFeed.Source? {
        let source = try sample(seenBy: observer, gate: gate)
        return { source }
    }
}
