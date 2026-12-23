// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Who an entry says reached its place, and whose connections a ledger counts.
struct DestinationLedgerUserTests {
    let service: Destination
    let agent = ActorID()
    let first = SessionID()
    let second = SessionID()
    /// A session's that began with the day and still runs.
    let life = LedgerScope.Life(start: .began(Clock.start))

    init() throws {
        service = try Places.service("svc-a", host: "api.a.example")
    }

    // MARK: Users

    @Test func `users come in the order they were first seen, each with its connections`() throws {
        let one = try Actors.app("app-a")
        let two = try Actors.app("app-b")
        let day = try Ledgers.day(of: [
            Record(one, service).with { $0.firstSeen = 12 }, Record(two, service),
            Record(one, service).with { $0.firstSeen = 11 },
        ])
        let users = try Ledgers.only(day).users
        #expect(users.named.map(\.subject) == [two, one])
        #expect(users.named.map(\.connections) == [1, 2])
        #expect(users.named.map(\.firstSeen) == [Clock.at(10), Clock.at(11)])
        #expect(users.leftOut == 0)
    }

    @Test func `two actors of one name are two users`() throws {
        let day = try Ledgers.day(of: [
            Record(Actors.app("app-a"), service), Record(Actors.app("app-a"), service),
        ])
        #expect(try Ledgers.only(day).users.named.map(\.connections) == [1, 1])
    }

    @Test func `an actor's sessions are one user, with the weakest basis its connections gave`() throws {
        let strong = try Actors.agent(agent, session: first)
        let weak = try Actors.agent(
            agent, session: second, rule: .executablePath, strength: .remembered, named: "Cursor"
        )
        let day = try Ledgers.day(of: [
            Record(strong, service), Record(weak, service).with { $0.firstSeen = 15 },
        ])
        let user = try #require(Ledgers.only(day).users.named.first)
        #expect(try Ledgers.only(day).users.named.count == 1)
        #expect(user.connections == 2)
        #expect(user.firstSeen == Clock.at(10))
        #expect(user.subject == weak)
    }

    /// What an actor was recognized by, from what says least of whose the program is. An agent the person confirmed has
    /// no registry entry, and one that was recognized by its path or its signature has.
    @Test func `an actor is named on its weakest ground: no registry entry, then its path, then its signature`(
    ) throws {
        let noEntry = try Subject(
            id: agent,
            session: nil,
            kind: .agent,
            name: .observed(ObservedString("program-x")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil)
        )
        let path = try Actors.agent(agent, session: nil, rule: .executablePath, named: "Cursor")
        let signature = try Actors.agent(agent, session: nil, rule: .codeSignature)
        for pair in [[noEntry, path], [noEntry, signature], [path, signature]] {
            for order in [pair, pair.reversed()] {
                let day = try Ledgers.day(of: order.enumerated().map { offset, subject in
                    Record(subject, service).with { $0.firstSeen = 10 + Double(offset) }
                })
                let users = try Ledgers.only(day).users.named
                #expect(users.map(\.subject) == [pair[0]])
                #expect(users.map(\.connections) == [2])
            }
        }
    }

    @Test func `what a program left over from a session reached is not said to be the agent's`() throws {
        let runs = try [
            Actors.agent(agent, session: first, running: .known(false)),
            Actors.agent(agent, session: second, running: .unknown(.notCovered)),
            Actors.agent(agent, session: second),
            Actors.agent(agent, session: second, running: .unknown(.notReported)),
        ]
        let day = try Ledgers.day(of: runs.enumerated().map { offset, subject in
            Record(subject, service).with { $0.firstSeen = 10 + Double(offset) }
        })
        let users = try Ledgers.only(day).users.named
        #expect(users.map(\.connections) == [1, 2, 1])
        #expect(users.map(\.subject.basis.sessionRootRunning) == [
            .known(false), .unknown(.notCovered), .known(true),
        ])
    }

    @Test func `a connection whose session ended while it was open is a left-over program's`() throws {
        let left = try Record(Actors.agent(agent, session: first, running: .known(false)), service)
        let open = try left.open(at: 12).with { $0.subject = try Actors.agent(agent, session: first) }
        let user = try #require(Ledgers.only(Ledgers.day(of: [open, left])).users.named.first)
        #expect(user.subject.basis.sessionRootRunning == .known(false))
        // Its basis never grows stronger again.
        let again = try left.with { $0.subject = try Actors.agent(agent, session: first) }
        let still = try #require(Ledgers.only(Ledgers.day(of: [open, left.open(at: 14), again])).users.named.first)
        #expect(still.subject.basis.sessionRootRunning == .known(false))
    }

    // MARK: Scope

    @Test func `a session's ledger is the day's with that session's connections alone`() throws {
        let one = try Actors.agent(agent, session: first)
        let two = try Actors.agent(agent, session: second)
        let app = try Actors.app("app-a")
        let host = try Places.host("files.drop.example")
        let records = [
            Record(one, service), Record(one, host), Record(two, service), Record(app, service), Record(app, .notKept),
        ]
        let session = try Ledgers.day(of: records, scope: LedgerScope(one, life: life))
        #expect(try session.entries == Ledgers.day(of: Array(records.prefix(2))).entries)
        #expect(session.scope == .session(first, actor: agent, account: .person, life: life))
        let actor = try Ledgers.day(of: records, scope: .actor(agent, account: .person))
        #expect(try actor.entries == Ledgers.day(of: Array(records.prefix(3))).entries)
        // A subject with no session is its actor, of the whole day.
        #expect(LedgerScope(app, life: life) == .actor(app.id, account: .person))
        #expect(try Ledgers.day(of: records, scope: LedgerScope(app, life: life)).entries.count == 2)
    }

    @Test func `a scope is one account's`() throws {
        let address = try Places.address(.ipv4(203, 0, 113, 1))
        let records = try [
            Record(Actors.app("app-a", agent), address), Record(Actors.otherAccount(agent), address),
        ]
        for account in [Subject.Account.person, .another] {
            let day = try Ledgers.day(of: records, scope: .actor(agent, account: account))
            #expect(day.entries.map(\.account) == [account])
        }
    }

    @Test func `a connection is counted in the scope of the subject its latest record names`() throws {
        let one = try Actors.agent(agent, session: first)
        let two = try Actors.agent(agent, session: second)
        let hold = HoldFacts(id: HoldID(), attempted: .known(5), outcome: .waiting)
        let last = Record(two, service)
        let before = last.open(at: 12).with {
            $0.subject = one
            $0.hold = hold
            $0.verdict = .hold
        }
        var ledger = DestinationLedger(start: Clock.start, scope: LedgerScope(one, life: life))
        try ledger.apply([before.input])
        #expect(ledger.day.entries.count == 1)
        try ledger.apply([last.input])
        #expect(ledger.day.entries.isEmpty)
        // A ledger of the other session knows what the connection was before it was that session's.
        let other = try Ledgers.day(of: [before, last], scope: LedgerScope(two, life: life))
        #expect(try Ledgers.only(other).decisions.holds.map(\.outcome) == [.waiting])
    }

    /// Which gaps a session's ledger has is in `DestinationLedgerCoverageTests`. What another program's connection does
    /// say is that Sight was only looking while the session ran, so its totals are the least there may have been.
    @Test func `a session's ledger has only its own connections' coverage`() throws {
        let one = try Actors.agent(agent, session: first)
        let sampled = try Record(Actors.app("app-a"), service).with {
            $0.coverage = ConnectionActivityTests.samplingCoverage
            $0.bytes = .unknown(.notCovered)
            $0.interval = .seconds(5)
        }
        let day = try Ledgers.day(of: [Record(one, service), sampled], scope: LedgerScope(one, life: life))
        #expect(day.coverage.existence == [.exact])
        #expect(day.coverage.longestInterval == nil)
        #expect(day.coverage.hasSightings)
        #expect(try Ledgers.only(day).connections == .atLeast(1))
    }
}
