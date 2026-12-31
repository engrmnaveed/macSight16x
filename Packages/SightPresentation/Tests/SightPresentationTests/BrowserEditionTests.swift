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
struct BrowserEditionTests {
    typealias Day = ActivityBrowserSessionTests

    @Test(arguments: [false, true])
    func `the first observer to see a change can no longer ask either page for the address`(
        hidden: Bool
    ) async throws {
        let run = try AgentsDay.session(named: "Claude Code")
        let id = try #require(run.subject.session)
        let cursor = try Day.source(of: run.subject, saying: [])
        let browsers = cursor.browsers
        let moment = AgentsDay.now
        let reader = AgentsSource(AgentsReader(source: cursor, running: RunningSessions { _ in
            SessionsGoingOn(all: [run], at: moment)
        }))
        let list = AgentsFeed(source: reader, context: ActivityDemoTests.context, refresh: .whenTold, now: { moment })
        let window = MainWindowState(section: .agents, day: .seenInFull)
        list.setShown(true)
        await list.settle()
        try list.open(#require(AgentsDay.list(list.page).agents.first?.id), in: window)
        let visit = try #require(list.visit)
        await visit.reads.reading?.value
        let glance = GlanceActorsFeed(
            isOfLooks: true, refresh: .everyMinute, now: { moment },
            source: { GlanceActorsFeed.Source(reader, context: ActivityDemoTests.context) }
        )
        glance.show(.connected)
        await glance.settle()
        try glance.toggle(.row(#require(GlanceDay.list(glance.actors).rows.first?.id)))
        await glance.settle()
        if hidden {
            glance.hide()
        }
        let address = "203.0.113.1"
        let sessionNames = { @MainActor in visit.page?.ledger?.rows.map(\.name.spoken) ?? [] }
        let places = { @MainActor () -> [String] in
            guard case .listed = glance.actors else { return [] }
            return (try? GlanceActorsFeedTests.places(glance)) ?? []
        }
        try #require(sessionNames().contains(address) && places().contains(address))
        let stale = Counter()
        withObservationTracking {
            _ = visit.page
            _ = glance.actors
        } onChange: {
            MainActor.assumeIsolated {
                if browsers.ids.contains(id), places().contains(address) || sessionNames().contains(address) {
                    stale.add()
                }
            }
        }
        let other = try Day.source(of: run.subject, saying: [id]).sharing(browsers)
        _ = try await other.tell(from: nil, at: AgentsDay.now)
        #expect(!sessionNames().contains(address) && !places().contains(address))
        list.stopDay()
        glance.stopDay()
        #expect(stale.value == 0)
    }

    @Test func `a prepared Network card from yesterday cannot return after the reset`() async throws {
        let run = try LookedDay.subject("Example", isAgent: true)
        let cursor = try Day.source(of: run, saying: [])
        let network = NetworkDay.feed(of: cursor)
        network.setShown(true)
        await network.settle()
        let reply = try #require(await network.keeper?.page(isOpen: false))
        network.setShown(false)
        cursor.browsers.beginAgain()
        #expect(network.page == nil)
        network.show(reply)
        #expect(network.page == nil)
        network.stopDay()
    }

    @Test(arguments: [false, true])
    func `a cancelled classification cannot change another cursor`(reset: Bool) async throws {
        let run = try AgentsDay.session(named: "Claude Code")
        let id = try #require(run.subject.session)
        let cursor = try Day.source(of: run.subject, saying: [])
        let gate = Gate()
        let day = AgentsDay.reading([run])
        let old = AgentsReading(
            inputs: [], dayStart: day.dayStart, connectionsCountedSince: day.connectionsCountedSince,
            connections: day.connections, sessions: day.goingOn, treatedAsBrowsers: [id], recognizesBots: true
        )
        let activity = NowSinceLookTests.feed(cursor)
        let agents = AgentsSource(browsers: cursor.browsers) { _ in
            await gate.pass()
            return old
        }
        let stage = NowStage(look: NowLastLook()) {
            NowFeed.Source(agents, activity: activity, sinceLook: cursor, context: ActivityDemoTests.context)
        }
        stage.feed.setShown(true)
        await gate.waitForArrivals(1)
        let pending = stage.feed.reads.reading
        stage.feed.setShown(false)
        if reset {
            cursor.browsers.beginAgain()
            activity.dayBeganAgain()
            stage.feed.dayBeganAgain()
            await activity.beginning?.value
        }
        let network = NetworkDay.feed(of: cursor)
        network.setShown(true)
        await network.settle()
        let before = try #require(network.page)
        await gate.letOneThrough()
        await pending?.value
        #expect(cursor.browsers.ids.isEmpty)
        #expect(network.page == before)
        stage.feed.stopDay()
        network.stopDay()
    }

    @Test func `an earlier request for the same cursor cannot add an identifier`() async throws {
        let subject = try LookedDay.subject("Example", isAgent: true)
        let old = try Day.source(of: subject, saying: [#require(subject.session)])
        let plain = try Day.source(of: subject, saying: [])
        let (gate, calls) = (Gate(), Counter())
        let source = DaySource.telling { position, moment in
            calls.add()
            if calls.value == 1 {
                await gate.pass()
                return try await old.tell(from: position, at: moment)
            }
            return try await plain.tell(from: position, at: moment)
        }
        let delayed = Task { try? await source.tell(from: nil, at: AgentsDay.now) }
        await gate.waitForArrivals(1)
        _ = try await source.tell(from: nil, at: AgentsDay.now)
        await gate.letOneThrough()
        _ = await delayed.value
        #expect(source.browsers.ids.isEmpty)
    }

    @Test func `neither a completed read nor its prepared agent rows belong to the next day`() async throws {
        let run = try AgentsDay.session(named: "Claude Code")
        let id = try #require(run.subject.session)
        let old = try Day.source(of: run.subject, saying: [id])
        let moment = AgentsDay.now
        let reader = AgentsReader(source: old, running: RunningSessions { _ in
            SessionsGoingOn(all: [run], at: moment)
        })
        let activity = NowSinceLookTests.feed(old)
        let source = NowFeed.Source(
            AgentsSource(reader), activity: activity, sinceLook: old, context: ActivityDemoTests.context
        )
        let request = NowWording.Given(
            isOffline: false, identities: AgentsIdentities(), lastLook: nil, budget: LookBudget()
        )
        _ = try await old.tell(from: nil, at: moment)
        let answer = LookBudget.Answer(old.browsers)
        let prepared = await NowWording(source: source).read(at: moment, request) { answer }
        try #require(prepared != nil && answer.rows != nil)
        old.browsers.beginAgain()
        #expect(answer.rows == nil)
        #expect(prepared?.edition.isCurrent == false)
        #expect(old.browsers.ids.isEmpty)
        activity.stopDay()
    }

    @Test func `a held timeline still warns while a place disappears`() async throws {
        let run = try LookedDay.subject("Example", isAgent: true)
        let id = try #require(run.session)
        let cursor = try Day.source(of: run, saying: [])
        let activity = NowSinceLookTests.feed(cursor)
        activity.recordingChanged(.heldLong)
        activity.setShown(true)
        await activity.settle()
        guard case let .timeline(page) = activity.page else { Issue.record("Missing timeline"); return }
        let warning = RecordingNotice.heldLong.line
        #expect(page.notes.contains(warning))
        let browsers = cursor.browsers
        #expect(browsers.include([SessionID(rawValue: UUID())], of: browsers.edition.day))
        #expect(activity.page == .unavailable(warning))
        let other = try Day.source(of: run, saying: [id]).sharing(cursor.browsers)
        _ = try await other.tell(from: nil, at: AgentsDay.now)
        for _ in 0 ..< 2 {
            if case let .timeline(page) = activity.page {
                #expect(page.notes.contains(warning))
                #expect(!Day.namesPlace(page.lines.map(\.spoken)))
            } else {
                #expect(activity.page == .unavailable(warning))
            }
            await activity.settle()
        }
        activity.stopDay()
    }
}
