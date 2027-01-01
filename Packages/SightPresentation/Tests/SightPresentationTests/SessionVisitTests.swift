// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
import SightUI
import Testing

@Suite(.hangCeiling)
@MainActor
struct SessionVisitTests {
    typealias Clock = ActivityFeedTests.Clock

    @MainActor
    struct List {
        let feed: AgentsFeed
        let window = MainWindowState(section: .agents, day: .seenInFull)
        let row: AgentRow.Identity
        let id: SessionID
        let clock = Clock(AgentsDay.now)

        init(gate: Gate? = nil, limit: Gate? = nil, ended: Bool = false) async throws {
            let agents = try AgentsDay.agents()
            let source = AgentsSource(browsers: .sampleDay, session: { session, moment in
                await gate?.pass()
                return ended ? nil : agents.sessionReading(of: session, at: moment)
            }, reading: { agents.reading(at: $0) })
            feed = AgentsDay.visiting(source, clock: clock, limit: limit)
            feed.setShown(true)
            await feed.settle()
            row = try #require(AgentsDay.list(feed.page).agents.first).id
            id = try #require(feed.session(of: row))
        }

        func open() throws -> SessionVisit {
            feed.open(row, in: window)
            #expect(window.agentsRoute == .session(id))
            return try #require(feed.visit)
        }
    }

    @Test func `open the row by its own session, then Escape and Back both forget it`() async throws {
        let list = try await List()
        for escape in [true, false] {
            let visit = try list.open()
            await visit.reads.reading?.value
            let agents = try AgentsDay.agents()
            let reading = try #require(agents.sessionReading(of: list.id, at: AgentsDay.now))
            let page = try #require(visit.page)
            #expect(try page.header == SessionPageDay.page(reading).header)
            #expect(page.id == list.row && page.notReadAgain == nil)
            #expect(list.feed.isRefreshing)
            _ = list.feed.section(in: list.window)
            if escape {
                #expect(list.window.goBackOnEscape())
            } else {
                list.window.goBack()
            }
            #expect(list.feed.visit == nil && visit.page == nil)
            #expect(list.window.agentsRoute == .list)
            await list.feed.settle()
        }
    }

    @Test func `a session that ended leaves its list`() async throws {
        let list = try await List(ended: true)
        let visit = try list.open()
        await visit.reads.reading?.value
        #expect(list.window.agentsRoute == .list && list.feed.visit == nil)
        await list.feed.settle()
        #expect(try !AgentsDay.list(list.feed.page).agents.isEmpty)
    }

    @Test func `the first limit includes queue time, another freezes the page, a later read recovers`() async throws {
        let (gate, limit) = (Gate(), Gate())
        let list = try await List(gate: gate, limit: limit)
        let before = list.feed.page
        let visit = try list.open()
        #expect(AgentsFeed.readLimit == .seconds(10))
        for call in 1 ... 4 {
            if call > 1 {
                list.feed.refresh()
            }
            await gate.waitForArrivals(call)
            await limit.waitForArrivals(call)
            if call == 1 {
                #expect(visit.page == nil && visit.unavailable == nil && list.feed.page == before)
            }
            if call.isMultiple(of: 2) {
                await gate.letOneThrough()
                await visit.reads.reading?.value
                await limit.letOneThrough()
                let page = try #require(visit.page)
                #expect(page.notReadAgain == nil && visit.unavailable == nil)
            } else {
                list.clock.set(AgentsDay.now.addingTimeInterval(Double(call * 60)))
                await limit.letOneThrough()
                await visit.reads.limit?.value
                if call == 1 {
                    #expect(visit.unavailable == .unavailable(.notRead))
                } else {
                    let page = try #require(visit.page)
                    #expect(page.notReadAgain != nil && page.timeline?.endsNow != true)
                }
                let frozen = visit.page
                await gate.letOneThrough()
                await visit.reads.reading?.value
                #expect(visit.page == frozen && list.window.agentsRoute == .session(list.id))
            }
        }
    }

    @Test(arguments: [9, 10])
    func `an answer arriving before the timer runs still respects the session deadline`(_ seconds: Int) async throws {
        let gate = Gate()
        let list = try await List(gate: gate)
        let visit = try list.open()
        await gate.waitForArrivals(1)
        list.clock.set(AgentsDay.now.addingTimeInterval(Double(seconds)))
        await gate.letOneThrough()
        await visit.reads.reading?.value
        #expect((visit.page != nil) == (seconds < 10))
        #expect((visit.unavailable == .unavailable(.notRead)) == (seconds == 10))
        list.feed.stopDay()
    }

    enum End: CaseIterable { case back, date, reset, stop, section }

    @Test(arguments: End.allCases)
    func `a late read cannot recreate the session or any of its labels`(_ end: End) async throws {
        let gate = Gate()
        let list = try await List(gate: gate)
        let visit = try list.open()
        await gate.waitForArrivals(1)
        await gate.letOneThrough()
        await visit.reads.reading?.value
        #expect(visit.page != nil)
        list.feed.refresh()
        await gate.waitForArrivals(2)
        let day = visit.reads.day
        switch end {
        case .back: list.window.goBack()
        case .section: list.window.select(.activity)
        case .date: list.clock.set(AgentsDay.at(24, 1))
        case .reset, .stop:
            list.feed.setShown(false)
            if end == .stop {
                list.feed.stopDay()
            } else {
                list.feed.dayBeganAgain()
            }
        }
        await gate.letOneThrough()
        await visit.reads.reading?.value
        #expect(list.window.agentsRoute == .list && list.feed.visit == nil)
        #expect(visit.reads.day > day && visit.page == nil && visit.unavailable == nil)
    }

    @Test(arguments: RecordingNotice.examples)
    func `a session never shows a whole figure under a warning`(_ notice: RecordingNotice) async throws {
        let list = try await List()
        let visit = try list.open()
        await visit.reads.reading?.value
        list.feed.recordingChanged(notice)
        await visit.reads.reading?.value
        if notice.keepsRuns {
            let page = try #require(visit.page)
            #expect(page.notice == notice.line && page.ledger == nil && page.summary == nil && page.timeline == nil)
        } else {
            #expect(visit.page == nil && list.feed.visit == nil)
        }
    }
}
