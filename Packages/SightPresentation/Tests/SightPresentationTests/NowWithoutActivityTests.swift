// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightPresentation
import Testing

/// Now where Agents has a source and Activity has none. The day still begins again for it, by the agents' own set of
/// the sessions known to be a browser's.
@MainActor
@Suite(.hangCeiling)
struct NowWithoutActivityTests {
    /// How the day comes to begin again.
    enum Beginning: CaseIterable, Sendable {
        case discovery
        case erase
    }

    private let run: OngoingSession
    private let browsers = BrowserSessions()
    private let stage: NowStage

    init() throws {
        run = try AgentsDay.session(named: "Claude Code")
        let moment = AgentsDay.now
        let source = try ActivityBrowserSessionTests.source(of: run.subject, saying: []).sharing(browsers)
        let sinceLook = try ActivityBrowserSessionTests.source(of: run.subject, saying: []).sharing(browsers)
        let agents = AgentsSource(AgentsReader(source: source, running: RunningSessions { [run] _ in
            SessionsGoingOn(all: [run], at: moment)
        }))
        stage = NowStage(look: NowLastLook.controlled(), refresh: .whenTold) {
            NowFeed.Source(
                agents, activity: .unavailable(), sinceLook: sinceLook, context: ActivityDemoTests.context
            )
        }
    }

    @Test(arguments: Beginning.allCases)
    func `a hidden Now lets go of the places it read`(_ beginning: Beginning) async throws {
        try await read()
        stage.feed.setShown(false)
        await stage.feed.lettingGo?.value
        try #require(holdsPlace)
        try begin(beginning)
        #expect(!holdsPlace)
        stage.feed.stopDay()
    }

    @Test(arguments: Beginning.allCases)
    func `a Now in sight reads anew and does not stay loading`(_ beginning: Beginning) async throws {
        try await read()
        let (reads, look) = (stage.feed.reads.started, stage.look.budget)
        try begin(beginning)
        #expect(!holdsPlace)
        #expect(stage.feed.reads.started > reads)
        #expect(stage.look.budget !== look)
        await stage.settle()
        #expect(throws: Never.self) { try stage.day() }
        // The source never says that the session is a browser's. Only what was learned keeps its place out.
        #expect(holdsPlace == (beginning == .erase))
        stage.feed.stopDay()
    }

    private func read() async throws {
        await stage.show()
        stage.feed.dayHasNewData()
        await stage.settle()
        _ = try stage.day()
        try #require(holdsPlace)
    }

    private func begin(_ beginning: Beginning) throws {
        switch beginning {
        case .discovery: try #require(browsers.include([#require(run.subject.session)], of: browsers.edition.day))
        case .erase: browsers.beginAgain()
        }
    }

    /// Whether the read that the feed keeps still has a place that the session connected to.
    private var holdsPlace: Bool {
        let kept = Mirror(reflecting: stage.feed.reads).descendant("shown") as? NowWording.Read
        return kept?.day.ledger.inputs(of: run.subject).contains { input in
            guard case let .connection(record) = input else { return false }
            return record.destination != .notKept
        } == true
    }
}
