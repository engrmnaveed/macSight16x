// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

/// The turns of a feed that reads the vitals each second, which a test lets come one by one. Out of sight the feed
/// cancels its task, and the wait ends as a sleep would.
actor Turns {
    private var next: AsyncStream<Void>.Continuation?
    private var waiters: [(count: Int, waiter: AsyncStream<Void>.Continuation)] = []

    /// How many turns were taken: the feed waits for one only once it has read the vitals.
    private(set) var taken = 0

    /// The feed's wait for its next turn.
    func wait() async {
        taken += 1
        for entry in waiters where entry.count <= taken {
            entry.waiter.finish()
        }
        waiters.removeAll { $0.count <= taken }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        next = continuation
        for await _ in stream {}
    }

    /// Returns once so many turns were taken, or the waiting task is cancelled.
    func waitUntilTaken(_ count: Int) async {
        guard taken < count else { return }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        waiters.append((count, continuation))
        for await _ in stream {}
    }

    /// Lets the next turn come, and returns once it was taken.
    func letOneCome() async {
        let count = taken + 1
        next?.finish()
        await waitUntilTaken(count)
    }
}

extension LookBudget.Clock {
    /// Time stands still across all parts and readers. A test can fire the requested deadline.
    static func held(_ timer: Pauses? = nil) -> Self {
        let start = ContinuousClock.now
        let wait = Pauses.given(timer)
        return Self(now: { start }, wait: { await wait($0 - start) })
    }
}

extension NowLastLook {
    static func controlled(staysAt moment: Date? = nil) -> NowLastLook {
        NowLastLook(LookBudget(moment, clock: .held()), stays: moment != nil)
    }
}

/// The Now section's feed over made-up vitals and a day a test gives, with its clock, its turns and its claims in the
/// test's hands. Nothing in it goes by time that passes.
@MainActor
final class NowStage {
    typealias Demo = ActivityDemoTests
    typealias Clock = ActivityFeedTests.Clock

    /// Every claim that the feed made, in order.
    final class Claims {
        fileprivate(set) var made: [AttentionBoard.Claim] = []
    }

    let clock: Clock
    let provider: ScriptedProvider
    let look: NowLastLook
    let turns = Turns()
    let claims = Claims()
    let feed: NowFeed

    init(
        clock: Clock = Clock(AgentsDay.now),
        look: NowLastLook = NowLastLook.controlled(staysAt: AgentsDay.at(9, 43)),
        table: [MetricSourceID: SourceCapabilities] = GlanceTable.laptop,
        isOfLooks: Bool = false,
        refresh: DayRefresh = .everyMinute,
        limit: Gate? = nil,
        callLimit: Gate? = nil,
        pauses: Pauses? = nil,
        source: (@MainActor () -> NowFeed.Source?)?
    ) {
        (self.clock, self.look) = (clock, look)
        let (turns, claims) = (turns, claims)
        provider = ScriptedProvider(table: table)
        feed = NowFeed(
            provider: provider,
            now: { clock.now },
            claim: { claims.made.append($0) },
            lastLook: look,
            isOfLooks: isOfLooks,
            refresh: refresh,
            waitForTurn: { await turns.wait() },
            waitForLimit: { await GlanceActorsFeedTests.pass(limit) },
            waitForCall: { await GlanceActorsFeedTests.pass(callLimit) },
            waitForSoon: Pauses.given(pauses),
            source: source
        )
    }

    /// The feed comes into sight. Returns once it has read the vitals, and what it reads of the day.
    func show() async {
        let taken = await turns.taken
        feed.setShown(true)
        await turns.waitUntilTaken(taken + 1)
        await settle()
    }

    /// The next turn, so many seconds after the sample day's now.
    func turn(at second: Double) async {
        clock.set(AgentsDay.now.addingTimeInterval(second))
        await turns.letOneCome()
        await settle()
    }

    /// Returns once what was asked for last was read or dropped, and a day that got too old was worded again.
    func settle() async {
        var waited: Task<Void, Never>?
        while let reading = feed.reads.reading, reading != waited {
            waited = reading
            await reading.value
        }
        await feed.reads.wordingAgain?.value
    }

    /// The network path as the vitals have it from now on.
    func connect(_ connectivity: NetworkConnectivity) async {
        await provider.record(MetricSample(source: MeterSources.network, time: clock.now, readings: [
            MetricID(NetworkMetrics.connectivity): .known(Double(connectivity.rawValue)),
        ]))
    }

    // MARK: Days

    /// The sample day as the app's demo mode gives it, seen by an observer. A gate holds the agents' read.
    static func sample(seenBy observer: DemoObserver = .everything, gate: Gate? = nil) throws -> NowFeed.Source {
        let activity = try Demo.activity(seenBy: observer)
        let agents = try DemoAgents(scenario: Demo.scenario, activity: activity)
        let now = AgentsDay.now
        return NowFeed.Source(
            AgentsSource(browsers: .sampleDay) { moment in
                await gate?.pass()
                return agents.reading(at: moment)
            },
            activity: .of(
                .sampleDay(activity), sensitiveReads: { activity.sensitiveReads(through: $0) },
                context: Demo.context, now: { now }
            ),
            sinceLook: .sampleDay(activity),
            context: Demo.context
        )
    }

    /// A day given whole, for the agents and for the lines alike.
    static func given(_ day: GivenDay) -> NowFeed.Source {
        let (reading, inputs) = (day.reading, day.inputs)
        let activity = DaySource.changes { _ in inputs }
        _ = activity.browsers.include(reading.ledger.browsers, of: activity.browsers.edition.day)
        return NowFeed.Source(
            AgentsSource(browsers: activity.browsers) { _ in reading },
            activity: ActivitySampledDayTests.feed(activity),
            sinceLook: .changes { _ in inputs },
            context: Demo.context
        )
    }

    // MARK: What a person reads

    /// What the page has of a day, or a failure where it shows something else.
    func day() throws -> NowDay {
        guard case let .listed(day) = feed.page.content else { throw AgentsFixtureFailure.otherPage }
        return day
    }

    /// The rows, part by part.
    func rows() throws -> [String] {
        try day().actors.rows.map(Self.words)
    }

    /// The lines, each with its clock time.
    func lines() throws -> [String] {
        try NowActivityTests.said(day().lines).map(\.description)
    }

    static func words(_ row: NowActorRow) -> String {
        let (name, project) = (AgentsDay.drawn(row.name), AgentsDay.drawn(row.project))
        let (line, places) = (AgentsDay.drawn(row.line), AgentsDay.drawn(row.places))
        return [name, project, row.length, line, places].compactMap(\.self).joined(separator: " | ")
    }

    /// The figures of the tiles.
    var figures: [String] {
        GlanceTileText.shown(feed.vitals.tiles, in: feed.vitals.window)
    }
}
