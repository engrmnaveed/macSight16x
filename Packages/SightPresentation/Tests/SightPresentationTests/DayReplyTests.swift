// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

@Suite(.hangCeiling)
@MainActor
struct DayReplyTests {
    enum Content: CaseIterable { case empty, unwatched, closed }

    @Test(arguments: Content.allCases, [RecordingNotice.held, .heldLong, .writeFailed])
    func `a warning takes the place of every empty or unread day until recording recovers`(
        _ content: Content, _ warning: RecordingNotice
    ) async {
        let source = DaySource.telling { from, moment in
            if content == .closed {
                return DayTelling(
                    nothingReadOf: NetworkDay.book(), after: from, at: moment, because: .notReadable, .looks
                )
            }
            let coverage = content == .empty ? DayCoverage.looks : DayCoverage([])
            return DayToldPagesTests.telling(after: from, mark: 1, [], coverage: coverage)
        }
        let activity = NowSinceLookTests.feed(source)
        let network = NetworkDay.feed(of: source)
        activity.setShown(true)
        network.setShown(true)
        await network.settle()
        await activity.settle()
        let ordinary = (activity.page, network.page)
        for notice in [warning, nil] {
            network.recordingChanged(notice)
            activity.recordingChanged(notice)
            await network.settle()
            await activity.settle()
            let held = NetworkUnavailable(title: warning.title, detail: warning.detail)
            #expect(network.page == (notice == nil ? ordinary.1 : .unavailable(held)))
            #expect(activity.page == (notice == nil ? ordinary.0 : .unavailable(warning.line)))
        }
    }

    enum Change: CaseIterable { case actor, kind, start }

    @Test(arguments: Change.allCases, [false, true])
    func `the same identifier cannot stand for a different run on opening or refresh`(
        _ change: Change, _ refresh: Bool
    ) async throws {
        let original = try SessionPageDay.reading()
        let run = original.session
        let subject = try Subject(
            id: change == .actor ? ActorID(rawValue: UUID()) : run.subject.id, session: run.subject.session,
            kind: change == .kind ? .bot : .agent, name: run.subject.name, basis: run.subject.basis
        )
        let replacement = OngoingSession(
            subject: subject, project: run.project, start: change == .start ? .began(AgentsDay.at(0, 1)) : run.start,
            activity: run.activity
        )
        let changed = AgentSessionReading(
            inputs: [], dayStart: original.dayStart, hasUnreadable: false,
            connectionsCountedSince: original.connectionsCountedSince, connections: original.connections,
            closed: nil, session: replacement, commands: .notWatched, files: .notWatched, unkeptPlaces: .noReasonNow
        )
        let (calls, list, now) = (Counter(), AgentsDay.reading([run]), AgentsDay.now)
        let source = AgentsSource(browsers: .sampleDay, session: { _, _ in
            calls.add()
            return refresh && calls.value == 1 ? original : changed
        }, reading: { _ in list })
        let feed = AgentsFeed(source: source, context: ActivityDemoTests.context, refresh: .whenTold, now: { now })
        let window = MainWindowState(section: .agents, day: .seenInFull)
        feed.setShown(true)
        await feed.settle()
        let row = try #require(AgentsDay.list(feed.page).agents.first)
        feed.open(row.id, in: window)
        let visit = try #require(feed.visit)
        await visit.reads.reading?.value
        if refresh {
            #expect(visit.page != nil)
            feed.refresh()
            await visit.reads.reading?.value
        }
        #expect(visit.page == nil && feed.visit == nil && window.agentsRoute == .list)
        feed.stopDay()
    }
}
