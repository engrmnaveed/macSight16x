// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightExplain
import SightFlows
import Testing

/// Whose account the sessions going on run in, and what is told of another login's: that there are so many, and
/// nothing else. The engine's word is made up here, and is its own in `SessionsGoingOnByTheEngineTests`.
@Suite(.timeLimit(.minutes(20)))
struct SessionsGoingOnAccountTests {
    /// The engine's word on a session whose first process runs as a user.
    private static func session(
        _ pid: Int32,
        as owner: Observed<UInt32>,
        in folder: String? = nil,
        life: SessionLife = .running(heldOpenBy: .root)
    ) throws -> AgentSession {
        var session = try SessionsGoingOnTests.session(pid, in: folder, life: life)
        session.owner = owner
        return session
    }

    private static func telling(_ rows: Int32...) async throws -> DayTelling {
        try await SessionsGoingOnTests.telling(rows.map { try SessionsGoingOnTests.row($0) })
    }

    // MARK: - Whose it is

    /// Whether the store has a row of it or not: one that another login's session left is not told either.
    @Test(arguments: [MadeMac.another, 503, 100_000], [false, true])
    func `one of another login is counted, and nothing else is told of it`(
        owner: UInt32, isStored: Bool
    ) async throws {
        let telling = isStored ? try await Self.telling(5, 6) : try await Self.telling(5)
        let going = try telling.sessionsGoingOn(in: SessionsGoingOnTests.snapshot([
            Self.session(5, as: .known(MadeMac.person)), Self.session(6, as: .known(owner)),
        ]))
        #expect(going.named?.map(\.subject.session) == [SessionsGoingOnTests.id(5)])
        #expect(going.inOtherAccounts == 1 && going.notStored == 0)
    }

    /// A program of the person's becomes root with one command, so what runs as root is told as theirs, whoever began
    /// it. So is what macOS runs as one of its own accounts, and what nobody knows the user of.
    @Test(arguments: [Observed.known(0), .known(260), .known(500), .known(4_294_967_294), .unknown(.notReported)])
    func `one of root, of a service account or of nobody known is told as the person's`(
        owner: Observed<UInt32>
    ) async throws {
        let snapshot = try SessionsGoingOnTests.snapshot([Self.session(5, as: owner), Self.session(6, as: owner)])
        let going = try await Self.telling(5).sessionsGoingOn(in: snapshot)
        #expect(going.named?.map(\.subject.account) == [.person])
        #expect(going.notStored == 1 && going.inOtherAccounts == 0)
    }

    /// Who the person is comes from the app: on another Mac, or in another login, the number is another.
    @Test func `the person is whoever the app says`() async throws {
        let snapshot = try SessionsGoingOnTests.snapshot([
            Self.session(5, as: .known(MadeMac.person)), Self.session(6, as: .known(MadeMac.another)),
        ])
        let telling = try await Self.telling(5, 6)
        let theirs = telling.sessionsGoingOn(in: snapshot, personUserID: MadeMac.another)
        #expect(theirs.named?.map(\.subject.session) == [SessionsGoingOnTests.id(6)] && theirs.inOtherAccounts == 1)
    }

    /// It is asked of the session as it stands: a first process can change the user it runs as.
    @Test func `one that becomes another login's is not told any more`() async throws {
        let telling = try await Self.telling(5)
        let before = try telling.sessionsGoingOn(in: SessionsGoingOnTests.snapshot([Self.session(5, as: .known(0))]))
        #expect(before.named?.count == 1 && before.inOtherAccounts == 0)
        let after = try telling.sessionsGoingOn(
            in: SessionsGoingOnTests.snapshot([Self.session(5, as: .known(MadeMac.another))])
        )
        #expect(after.sessions == .known([]) && after.inOtherAccounts == 1 && after.notStored == 0)
    }

    @Test func `one that is over is not counted`() async throws {
        let going = try await Self.telling().sessionsGoingOn(in: SessionsGoingOnTests.snapshot([
            Self.session(5, as: .known(MadeMac.another), life: .ended(stillRunning: 1)),
            Self.session(6, as: .known(MadeMac.another)), Self.session(7, as: .known(503)),
        ]))
        #expect(going.inOtherAccounts == 2)
    }

    /// "No agents found." would be false of this Mac, and whose they are is not said by leaving it out.
    @Test func `none is not said while one goes on in another login`() async throws {
        let telling = try await Self.telling()
        let beside = try telling.sessionsGoingOn(
            in: SessionsGoingOnTests.snapshot([Self.session(6, as: .known(MadeMac.another))])
        )
        #expect(beside.sessions == .known([]) && beside.notStored == 0 && !beside.isNone)
        let after = try telling.sessionsGoingOn(in: SessionsGoingOnTests.snapshot([
            Self.session(6, as: .known(MadeMac.another), life: .ended(stillRunning: 0)),
        ]))
        #expect(after.isNone)
    }

    /// Nothing is said of a project that is not shown, not even by the name of the one that is.
    @Test func `another login's project does not change how the person's is named`() async throws {
        let going = try await Self.telling(5).sessionsGoingOn(in: SessionsGoingOnTests.snapshot([
            Self.session(5, as: .known(MadeMac.person), in: "/opt/one/site"),
            Self.session(6, as: .known(MadeMac.another), in: "/opt/two/site"),
        ]))
        #expect(going.named?.map(\.project) == [.named(ObservedString("site"), parent: nil)])
        #expect(going.named?.first?.tellApart?.project?.parent == nil)
    }

    /// The count goes with the sessions: where those are not known, neither is it.
    @Test func `none is counted while the sessions are not known`() async throws {
        let sessions = try [Self.session(6, as: .known(MadeMac.another))]
        let telling = try await Self.telling()
        let stopped = telling.sessionsGoingOn(
            in: SessionsGoingOnTests.snapshot(sessions, notObservedSince: Clock.at(50))
        )
        #expect(stopped.sessions == .unknown(.notReported) && stopped.inOtherAccounts == 0 && !stopped.isNone)
    }
}
