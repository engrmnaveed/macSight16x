// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

@MainActor
@Suite(.hangCeiling)
struct DayBeginningTests {
    typealias Day = ActivityBrowserSessionTests

    private let moment = AgentsDay.now
    private let context = ActivityDemoTests.context

    @Test func `hidden pages lose their books and spoken words at discovery`() async throws {
        let subject = try LookedDay.subject("Example", isAgent: true)
        let source = try Day.source(of: subject, saying: [])
        let network = NetworkDay.feed(of: source)
        let detail = NowSinceLookTests.feed(source)
        let day = try NowStage.sample()
        let stage = NowStage(look: NowLastLook(NowSinceLookTests.paused())) {
            NowFeed.Source(
                day.agents,
                activity: NowSinceLookTests.feed(source),
                sinceLook: source,
                context: day.context
            )
        }
        network.setShown(true)
        await network.settle()
        network.setShown(false)
        let reply = try #require(await network.keeper?.page(isOpen: false))
        try #require(await Day.namesPlace(Day.opened(detail, at: .detail)))
        await stage.show()
        try #require(Day.namesPlace(stage.lines()))
        weak var previous = stage.feed.told.budget
        stage.feed.setShown(false)
        await stage.feed.lettingGo?.value
        let look = stage.look.moment
        try #require(look != nil && previous != nil)
        let other = try Day.source(of: subject, saying: [#require(subject.session)]).sharing(source.browsers)
        _ = try await other.tell(from: nil, at: moment)
        network.show(reply)
        #expect(detail.page == nil && network.page == nil)
        await stage.feed.wording?.source.activity.beginning?.value
        #expect(previous == nil)
        previous = nil
        if case .listed = stage.feed.told.content {
            Issue.record("Hidden Now retained its lines")
        }
        #expect(stage.look.moment == look)
        await detail.beginning?.value
        await network.beginning?.value
        #expect(await detail.wording?.keepsNothing == true)
        #expect(await network.keeper?.keepsNothing == true)
        #expect(await network.keeper?.page(isOpen: true) == nil)
        network.stopDay()
        detail.stopDay()
        stage.feed.stopDay()
    }

    @Test(arguments: [true, false])
    func `the open session and Glance notify their views before the new read answers`(_ session: Bool) async throws {
        let run = try AgentsDay.session(named: "Claude Code")
        let id = try #require(run.subject.session)
        let cursor = try Day.source(of: run.subject, saying: []).sharing(BrowserSessions())
        let (gate, pause, changes) = (Gate(), Counter(), Counter())
        let agents = AgentsSource(AgentsReader(source: cursor, running: RunningSessions { [moment] _ in
            if pause.value > 0 {
                await gate.pass()
            }
            return SessionsGoingOn(all: [run], at: moment)
        }))
        let list = AgentsFeed(source: agents, context: context, refresh: .whenTold, now: { [moment] in moment })
        let glance = GlanceActorsFeed(isOfLooks: true, refresh: .everyMinute, now: { [moment] in moment }, source: {
            GlanceActorsFeed.Source(agents, context: ActivityDemoTests.context)
        })
        let window = MainWindowState(section: .agents, day: .seenInFull)
        weak var opened: SessionVisit?
        if session {
            list.setShown(true)
            await list.settle()
            try list.open(#require(AgentsDay.list(list.page).agents.first?.id), in: window)
            opened = list.visit
            await opened?.reads.reading?.value
            try #require(opened?.page?.ledger?.rows.first?.name.spoken == "203.0.113.1")
        } else {
            glance.show(.connected)
            await glance.settle()
            try glance.toggle(.row(#require(GlanceDay.list(glance.actors).rows.first?.id)))
            await glance.settle()
            try #require(Day.namesPlace(GlanceActorsFeedTests.places(glance) ?? []))
        }
        withObservationTracking {
            _ = list.visit?.page
            _ = glance.actors
        } onChange: { changes.add() }
        pause.add()
        let other = try Day.source(of: run.subject, saying: [id]).sharing(cursor.browsers)
        _ = try await other.tell(from: nil, at: moment)
        #expect(changes.value > 0)
        await gate.waitForArrivals(1)
        #expect(opened == nil && list.visit == nil && list.page == nil)
        #expect(changes.value > 0)
        if case .listed = glance.actors {
            Issue.record("Old places while waiting")
        }
        await gate.letOneThrough()
        await list.settle()
        await glance.settle()
        list.stopDay()
        glance.stopDay()
    }

    @Test func `a prepared session cannot speak its old address on reopening`() async throws {
        let run = try AgentsDay.session(named: "Claude Code")
        let id = try #require(run.subject.session)
        let cursor = try Day.source(of: run.subject, saying: []).sharing(BrowserSessions())
        let reader = AgentsReader(source: cursor, running: RunningSessions { [moment] _ in
            SessionsGoingOn(all: [run], at: moment)
        })
        let before = try #require(await reader.reading(of: id, at: moment))
        let agents = AgentsSource(browsers: reader.browsers, session: { _, _ in before }, reading: {
            await reader.reading(at: $0)
        })
        let list = AgentsFeed(source: agents, context: context, refresh: .whenTold, now: { [moment] in moment })
        let window = MainWindowState(section: .agents, day: .seenInFull)
        list.setShown(true)
        await list.settle()
        let row = try #require(AgentsDay.list(list.page).agents.first?.id)
        let set = reader.browsers
        _ = set.include([id], of: set.edition.day)
        #expect(list.session(of: row) == nil)
        list.open(row, in: window)
        #expect(list.visit == nil)
        await list.settle()
        if list.visit == nil {
            try list.open(#require(AgentsDay.list(list.page).agents.first?.id), in: window)
        }
        await list.visit?.reads.reading?.value
        #expect(list.visit == nil)
        #expect(!Day.namesPlace(list.visit?.page?.ledger?.rows.map(\.name.spoken) ?? []))
        list.stopDay()
    }

    @Test func `a cancelled Now read cannot delay Activity`() async throws {
        let subject = try LookedDay.subject("Example", isAgent: true)
        let day = try Day.source(of: subject, saying: [])
        let (calls, hold) = (Counter(), Gate())
        let cursor = DaySource.telling(coverage: .looks) { position, moment in
            calls.add()
            if calls.value == 1 {
                await hold.pass()
            }
            return try await day.tell(from: position, at: moment)
        }
        let other = try Day.source(of: subject, saying: [#require(subject.session)]).sharing(cursor.browsers)
        let activity = NowSinceLookTests.feed(cursor)
        let sample = try NowStage.sample()
        let stage = NowStage {
            NowFeed.Source(sample.agents, activity: activity, sinceLook: day, context: sample.context)
        }
        stage.feed.setShown(true)
        await hold.waitForArrivals(1)
        stage.feed.setShown(false)
        activity.setShown(true)
        await activity.settle()
        try #require(Day.namesPlace(ActivityFeedAgainTests.spoken(activity)))
        let changed = Counter()
        withObservationTracking { _ = activity.page } onChange: { changed.add() }
        _ = try await other.tell(from: nil, at: moment)
        await activity.settle()
        #expect(changed.value > 0)
        #expect((try? ActivityFeedAgainTests.spoken(activity)) == ["Example was online."])
        await hold.letOneThrough()
        await stage.settle()
        activity.stopDay()
        stage.feed.stopDay()
    }

    @Test func `erase during refresh`() async throws {
        let subject = try LookedDay.subject("Example", isAgent: true)
        let day = try Day.source(of: subject, saying: [])
        let erased = Counter()
        let cursor = DaySource.telling(coverage: .looks) { position, moment in
            if erased.value == 0 {
                return try await day.tell(from: position, at: moment)
            }
            return DayToldPagesTests.telling(of: NetworkDay.book(edition: 2), after: nil, mark: 1, [], coverage: .looks)
        }
        let activity = NowSinceLookTests.feed(cursor)
        activity.setShown(true)
        await activity.settle()
        let set = cursor.browsers
        let first = set.edition
        try #require(set.include([#require(subject.session)], of: first.day))
        #expect(set.edition.day != first.day)
        erased.add()
        set.beginAgain()
        for _ in 0 ..< 3 {
            await Task.yield()
            await activity.settle()
        }
        #expect(!Day.namesPlace((try? ActivityFeedAgainTests.spoken(activity)) ?? []))
        activity.stopDay()
    }
}

extension DayBeginningTests {
    @Test func `the deadline after discovery keeps the new rows and the original look time`() async throws {
        let day = try NowStage.sample()
        let (hold, limit) = (Gate(), Gate())
        let extra = DaySource.telling { _, _ in
            await hold.pass()
            throw CancellationError()
        }
        let look = NowLastLook(NowSinceLookTests.paused())
        let stage = NowStage(look: look, limit: limit) {
            NowFeed.Source(day.agents, activity: day.activity, sinceLook: extra, context: day.context)
        }
        stage.feed.setShown(true)
        await hold.waitForArrivals(1)
        await limit.waitForArrivals(1)
        weak var answer = stage.feed.answered
        try #require(answer?.rows != nil)
        let set = try #require(day.activity.browsers)
        _ = set.include([SessionID(rawValue: UUID())], of: set.edition.day)
        #expect(answer == nil)
        answer = nil
        #expect(look.moment == NowSinceLookTests.look)
        try #require(stage.feed.reads.started == 2)
        await hold.waitForArrivals(2)
        await limit.waitForArrivals(2)
        await limit.letOneThrough()
        await limit.letOneThrough()
        await stage.feed.reads.limit?.value
        #expect(look.budget.exhausted)
        #expect((try? stage.rows().isEmpty) == false)
        #expect((try? stage.day().lines?.unavailable) != nil)
        await hold.letOneThrough()
        await hold.letOneThrough()
        stage.feed.stopDay()
    }

    @Test(arguments: [RecordingNotice.diskFull, .anotherCopy])
    func `queued expiry cannot cover either window's recording notice`(_ notice: RecordingNotice) async throws {
        let look = NowLastLook(NowSinceLookTests.paused())
        let blocked = Gate()
        let source = DaySource.telling { _, _ in
            await blocked.pass()
            throw CancellationError()
        }
        let stages = try (0 ..< 2).map { _ in
            let sample = try NowStage.sample()
            return NowStage(look: look) {
                NowFeed.Source(sample.agents, activity: sample.activity, sinceLook: source, context: sample.context)
            }
        }
        for stage in stages {
            stage.feed.setShown(true)
        }
        await blocked.waitForArrivals(2)
        look.budget.use(LookBudget.timeLimit)
        for stage in stages {
            stage.feed.recordingChanged(notice)
            #expect(stage.feed.answered?.rows == nil)
        }
        await look.budget.discardBooks()
        for stage in stages {
            await stage.settle()
            await blocked.letOneThrough()
            #expect(stage.feed.page.content == .unavailable(notice.line))
            stage.feed.stopDay()
        }
    }
}
