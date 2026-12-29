// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore
@testable import SightExplain
import SightFlows
import Testing

/// What is said of an agent that runs and that the store gave no row of: that it comes, only where the store gave every
/// session that it has of the day.
@Suite(.timeLimit(.minutes(20)))
struct SessionsGoingOnNoRowTests {
    private typealias Made = SessionsGoingOnTests

    /// Three sessions go on, and the first of them was first seen by an earlier start of Sight.
    private static func going(_ change: (inout MadeDay) throws -> Void) async throws -> SessionsGoingOn {
        var day = MadeDay()
        try day.read(day.open(at: 0, streamOffset: Made.offset), through: 100)
        day.sessions = try [Made.row(5, firstSeen: -500), Made.row(6, firstSeen: 20), Made.row(7, firstSeen: 30)]
        try change(&day)
        var page = DayPage(over: DayStore(day))
        return try await page.read(at: 100).sessionsGoingOn(in: Made.snapshot([
            Made.session(5), Made.session(6, firstSeen: 20), Made.session(7, firstSeen: 30),
        ]))
    }

    private static func notices(_ going: SessionsGoingOn) -> Set<AgentsNotice> {
        AgentsNotice.all(of: going, formatter: AgentsWords.context.formatter)
    }

    /// The store writes it some seconds later, so a page may say that it comes, and asks again soon.
    @Test func `one that has no row yet is said to come`() async throws {
        let going = try await Self.going { $0.sessions.removeLast() }
        #expect(going.named?.compactMap(\.subject.session) == [Made.id(5), Made.id(6)])
        #expect(going.notStored == 1 && going.mayChangeSoon)
        #expect(try Self.notices(going) == [.notListedYet(AgentsNotice.count(1))])
    }

    /// Its row is there, and says in no way this version knows by what rule the agent was recognized. So it is not
    /// found by the root that the engine has, and nothing says that another row comes.
    @Test func `one is not said to come while a row does not say by what rule its agent was recognized`() async throws {
        let going = try await Self.going { day in
            let last = day.sessions.removeLast()
            var root = last.session.root
            root.rule = .executablePath
            let program = FlowRootProgram(
                session: root, path: last.session.rootProgram.path, signing: last.session.rootProgram.signing,
                isRuleKnown: false
            )
            try day.sessions.append(FlowSessionRecord(
                id: last.id, actorID: last.actorID, outerID: nil,
                session: FlowSession(
                    rootProgram: program, actor: last.session.actor, outer: nil, isChainComplete: true,
                    project: .absent, hostName: .absent, firstSeen: last.session.firstSeen, firstSeenIsStart: false,
                    end: nil
                )
            ))
        }
        #expect(going.notStored == 1 && !going.mayChangeSoon && !going.isNone)
        #expect(try Self.notices(going) == [.notListed(AgentsNotice.count(1))])
    }

    /// The oldest are left out at every read, so none of them ever comes.
    @Test func `one that is left out of a day with too many sessions is not said to come`() async throws {
        let going = try await Self.going { $0.sessionsRead = 2 }
        #expect(going.named?.compactMap(\.subject.session) == [Made.id(6), Made.id(7)])
        #expect(going.notStored == 1 && !going.mayChangeSoon && !going.isNone)
        #expect(try Self.notices(going) == [.notListed(AgentsNotice.count(1))])
    }

    /// Which session a row was of that cannot be read, nothing says.
    @Test func `one is not said to come while a stored row cannot be read`() async throws {
        let going = try await Self.going { day in
            day.sessions.removeLast()
            day.unreadableSessions = 1
        }
        #expect(going.notStored == 1 && !going.mayChangeSoon && !going.isNone)
        #expect(try Self.notices(going) == [.notListed(AgentsNotice.count(1))])
    }

    /// Nothing is said of a day that was not read whole where every one that goes on has its row.
    @Test func `with a row for each there is nothing to say`() async throws {
        let unreadable = try await Self.going { $0.unreadableSessions = 1 }
        let cut = try await Self.going { day in
            try day.sessions.append(Made.row(9, firstSeen: -900, ended: 10))
            day.sessionsRead = 3
        }
        for going in [unreadable, cut] {
            #expect(!going.areAllRowsRead && going.hasEvery && !going.mayChangeSoon && Self.notices(going).isEmpty)
        }
    }
}
