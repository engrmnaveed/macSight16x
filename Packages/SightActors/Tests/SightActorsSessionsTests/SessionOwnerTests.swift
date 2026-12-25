// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Whose account a session runs in (actors-and-agents §4, "Whose it is"): the account its root process runs as, by the
/// root's own record, and nobody else's.
@Suite("Session engine: whose account a session runs in", .hangCeiling)
struct SessionOwnerTests {
    /// Another person's login on the made-up Mac. The person's is 501.
    static let another: UInt32 = 502

    static let accounts: [Observed<UInt32>] = [
        .known(501), .known(another), .known(0), .known(200), .unknown(.notReported), .unknown(.notCovered),
    ]

    @Test(arguments: accounts)
    func `a session has the account of its root's record`(account: Observed<UInt32>) throws {
        var run = FirstFile.whole()
        let agent = run.world.start(700, .agent, owner: account)
        run.run()

        #expect(try #require(run.engine.session(agent)).owner == account)
    }

    @Test func `an account of a process below it, or of the one above it, is not its own`() throws {
        var run = FirstFile.whole()
        let login = run.world.start(600, .shell, owner: .known(0))
        let agent = run.world.start(700, .agent, parent: login, owner: .known(Self.another))
        run.world.start(701, .curl, parent: agent, owner: .known(0))
        run.world.start(702, .agent, parent: agent, owner: .known(501))
        run.run()

        #expect(run.engine.sessions.count == 1)
        #expect(try #require(run.engine.session(agent)).owner == .known(Self.another))
    }

    /// What the root's records said one after the other, and what the session says in the end.
    struct Following: CustomTestStringConvertible {
        var name: String
        var said: [Observed<UInt32>]
        var owner: Observed<UInt32>

        var testDescription: String {
            name
        }
    }

    @Test(arguments: [
        Following(name: "read late", said: [.unknown(.notReported), .known(another)], owner: .known(another)),
        Following(name: "became root", said: [.known(501), .known(0)], owner: .known(0)),
        Following(
            name: "became root, then the person",
            said: [.known(501), .known(0), .known(501)], owner: .known(501)
        ),
        Following(name: "no longer read", said: [.known(another), .unknown(.notCovered)], owner: .known(another)),
        Following(
            name: "no longer read, then read again",
            said: [.known(501), .unknown(.notReported), .known(0)], owner: .known(0)
        ),
        Following(
            name: "never read",
            said: [.unknown(.notReported), .unknown(.notCovered)], owner: .unknown(.notReported)
        ),
    ])
    func `it follows its root's account, and one that was known stays`(row: Following) throws {
        var run = FirstFile.whole()
        let agent = run.world.start(700, .agent, owner: row.said[0])
        run.run()
        for account in row.said.dropFirst() {
            run.world.runAs(agent, account)
            run.run()
        }

        #expect(try #require(run.engine.session(agent)).owner == row.owner)
    }

    @Test func `the root's last record gives it too`() throws {
        var run = FirstFile.whole()
        let agent = run.world.start(700, .agent, owner: .unknown(.notReported))
        run.run()
        run.world.records[agent]?.ownerUserID = .known(Self.another)
        run.world.exit(agent)
        run.run()

        let session = try #require(run.engine.session(agent))
        #expect(session.life.isEnded && session.owner == .known(Self.another))
    }

    @Test func `the account of another agent that its root runs later is that one's alone`() throws {
        var run = FirstFile.whole()
        let process = run.world.start(700, .agent, owner: .known(501))
        run.run()
        run.world.runAs(process, .known(Self.another), .otherAgent)
        run.run()

        #expect(try #require(run.engine.session(process)).owner == .known(501))
        #expect(try #require(run.engine.session(process, EngineRegistry.otherAgent)).owner == .known(Self.another))
    }

    @Test func `a reader is told of a change of it once, as a change that keeps the contract`() {
        var driver = SeamDriver()
        driver.subscribe(1)
        let agent = driver.world.start(700, .agent, owner: .unknown(.notReported))
        driver.run()
        for account in [Observed.known(Self.another), .unknown(.notReported), .known(Self.another)] {
            driver.world.tick()
            driver.world.runAs(agent, account)
            driver.run()
        }

        let told = driver.read(1).compactMap { event -> Observed<UInt32>? in
            guard case let .changed(session, _) = event else { return nil }
            return session.owner
        }
        #expect(told == [.known(Self.another)])
        #expect(driver.violations(1).isEmpty)
    }

    // MARK: - Another person's

    /// Whose a session is for the person of the made-up Mac.
    static let kinds: [(account: Observed<UInt32>, kind: AccountKind)] = [
        (.known(501), .person), (.known(another), .anotherLogin),
        // Root and the accounts macOS runs services under are nobody else's: a program of the person's own becomes root
        // with one command.
        (.known(0), .system), (.known(200), .system),
        (.unknown(.notReported), .notKnown),
    ]

    @Test(arguments: kinds)
    func `root and an account not known are not another person's`(
        account: Observed<UInt32>, kind: AccountKind
    ) throws {
        var driver = SeamDriver()
        let agent = driver.world.start(700, .agent, owner: account)
        driver.run()

        #expect(try #require(driver.session(agent)).accountKind(personUserID: 501) == kind)
        #expect(driver.seam.snapshot().goingOnInAnotherLogin(personUserID: 501) == (kind == .anotherLogin ? 1 : 0))
    }

    @Test func `only sessions that go on are counted as another person's`() {
        var driver = SeamDriver()
        let over = driver.world.start(700, .agent, owner: .known(Self.another))
        driver.world.start(701, .agent, owner: .known(Self.another))
        driver.world.start(702, .agent, owner: .known(Self.another + 1))
        driver.world.start(703, .agent, owner: .known(501))
        driver.world.start(704, .agent, owner: .known(0))
        driver.run()
        driver.world.tick()
        driver.world.exit(over)
        driver.run()

        #expect(driver.seam.snapshot().goingOnInAnotherLogin(personUserID: 501) == 2)
        #expect(driver.seam.snapshot().goingOnInAnotherLogin(personUserID: Self.another) == 2)
        #expect(SessionSnapshot.empty.goingOnInAnotherLogin(personUserID: 501) == 0)
    }
}
