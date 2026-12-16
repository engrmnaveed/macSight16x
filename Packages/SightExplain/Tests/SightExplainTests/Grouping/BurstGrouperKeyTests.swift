// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A connection is in the burst of its current key, and a burst shows only what its key says (the lead's ruling W1
/// on the review of M2-10's grouping).
struct BurstGrouperKeyTests {
    static let code = BurstGrouperTests.code

    /// One actor's subject in one session, with the basis given.
    static func agent(
        _ actor: ActorID,
        _ session: SessionID,
        running: Observed<Bool> = .known(true),
        strength: AttributionStrength = .observed,
        rule: MatchRule = .codeSignature,
        name: String = "Claude Code"
    ) throws -> Subject {
        try Subject(
            id: actor,
            session: session,
            kind: .agent,
            name: .registered(BundledRegistry.entry(named: name)),
            basis: Subject.Basis(strength: strength, rule: rule, sessionRootRunning: running)
        )
    }

    @Test func `a record that names another actor moves its connection to that actor's burst`() throws {
        let code = try #require(Self.code)
        let app = try Subjects.observed("app-a")
        let other = try Subjects.observed("app-b")
        let moving = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(moving, subject: app, destination: code, firstSeen: 0)),
            Flow.ended(app, code, from: 1, to: 2),
            .connection(Flow.record(moving, subject: other, destination: code, firstSeen: 0, lastSeen: 3)),
        ])
        #expect(bursts.map(\.subject.id) == [app.id, other.id], "\(outline(bursts))")
        #expect(bursts.map(\.connections) == [1, 1])
        #expect(bursts.map(\.openConnections) == [0, 1])
        // Placed at the moment of the record that moved it, which is not when it started.
        #expect(bursts.last?.firstSighting == Burst.Sighting(time: Clock.at(3), isStart: false))
    }

    @Test func `a record that names another session of the actor moves its connection to that session's burst`(
    ) throws {
        let code = try #require(Self.code)
        let actor = ActorID()
        let first = try Self.agent(actor, SessionID())
        let second = try Self.agent(actor, SessionID())
        let moving = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(moving, subject: first, destination: code, firstSeen: 0)),
            .connection(Flow.record(moving, subject: second, destination: code, firstSeen: 0, lastSeen: 4, end: 5)),
            Flow.ended(second, code, from: 6, to: 7),
        ])
        #expect(bursts.map(\.subject.session) == [first.session, second.session], "\(outline(bursts))")
        #expect(bursts.map(\.connections) == [0, 2])
        #expect(bursts.last?.firstSighting.time == Clock.at(5))
    }

    @Test func `one actor's connections under two accounts are two bursts, in either order`() throws {
        let person = try Subjects.observed("app-a")
        let other = try Subject(
            id: person.id,
            session: nil,
            kind: person.kind,
            name: person.name,
            basis: person.basis,
            account: .another
        )
        let address = try Places.address(Destinations.codexAddress)
        for (first, second) in [(person, other), (other, person)] {
            let inputs: [BurstGrouper.Input] = try [
                .connection(Flow.record(ConnectionID(), subject: first, destination: address, firstSeen: 0, end: 1)),
                .connection(Flow.record(ConnectionID(), subject: second, destination: address, firstSeen: 2, end: 3)),
                Marks.watermark(4),
            ]
            let bursts = BurstGrouper.group(inputs)
            #expect(bursts.map(\.subject.account) == [first.account, second.account], "\(outline(bursts))")
            #expect(bursts.map(\.connections) == [1, 1])
            #expect(bursts.map(\.subject.id) == [person.id, person.id])
            // The reference grouper keys by the account as well.
            var reference = ReferenceGrouper(configuration: .standard)
            reference.apply(inputs)
            #expect(reference.all.map(\.subject.account) == bursts.map(\.subject.account))
            // Each row says whose account it is: the person's own address is not another account's, nor the reverse.
            let titles = bursts.compactMap { ConnectionRow($0, session: nil, context: Words.context) }
                .map { $0.destination.title.reading(.styled).text }
            let expected = [first, second].map {
                $0.account == .another ? "Another account on this Mac" : "Not recognized"
            }
            #expect(titles == expected)
        }
        // A record that names the other account moves its open connection to that account's burst.
        let moving = ConnectionID()
        let moved = try BurstGrouper.group([
            .connection(Flow.record(moving, subject: person, destination: address, firstSeen: 0)),
            .connection(Flow.record(moving, subject: other, destination: address, firstSeen: 0, lastSeen: 2, end: 3)),
            Marks.watermark(4),
        ])
        #expect(moved.map(\.subject.account) == [.person, .another], "\(outline(moved))")
        #expect(moved.map(\.connections) == [0, 1])
    }

    @Test func `an address that later gets its name moves its connection to the burst of that name`() throws {
        let app = try Subjects.observed("app-a")
        let address = try Places.address(.ipv4(203, 0, 113, 7))
        let named = try Places.host("files.drop.example")
        let moving = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(moving, subject: app, destination: address, firstSeen: 0)),
            Flow.ended(app, address, from: 1, to: 2),
            .connection(Flow.record(moving, subject: app, destination: named, firstSeen: 0, lastSeen: 3, end: 4)),
            Flow.ended(app, named, from: 5, to: 6),
        ])
        #expect(bursts.map(\.destination) == [address, named], "\(outline(bursts))")
        #expect(bursts.map(\.connections) == [1, 2])
        #expect(bursts.first?.hosts == Burst.Hosts(named: [], leftOut: 0, notNamed: 1))
        #expect(bursts.last?.hosts.named.map(\.untrusted) == ["files.drop.example"])
        #expect(bursts.last?.hosts.notNamed == 0)
    }

    @Test func `a burst carries the weakest basis any record in it gave, never the last one's`() throws {
        let code = try #require(Self.code)
        let actor = ActorID()
        let session = SessionID()
        let long = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(
                long,
                subject: Self.agent(actor, session, running: .unknown(.notReported)),
                destination: code,
                firstSeen: 0
            )),
            Flow.ended(Self.agent(actor, session, running: .known(false)), code, from: 1, to: 2),
            Flow.ended(Self.agent(actor, session, strength: .remembered), code, from: 3, to: 4),
            .connection(Flow.record(
                long,
                subject: Self.agent(actor, session),
                destination: code,
                firstSeen: 0,
                lastSeen: 5,
                end: 6
            )),
        ])
        #expect(bursts.count == 1, "\(outline(bursts))")
        let subject = try #require(bursts.first?.subject)
        #expect(subject.id == actor && subject.session == session)
        #expect(subject.basis == Subject.Basis(
            strength: .remembered,
            rule: .codeSignature,
            sessionRootRunning: .known(false)
        ))
    }

    @Test(arguments: [
        (Observed<Bool>.known(true), Observed<Bool>.unknown(.notReported), Observed<Bool>.unknown(.notReported)),
        (.unknown(.notReported), .unknown(.notCovered), .unknown(.notCovered)),
        (.unknown(.notCovered), .known(false), .known(false)),
        (.known(false), .known(true), .known(false)),
    ])
    func `a root not known to be running is weaker than one running, and one not running the weakest`(
        first: Observed<Bool>,
        second: Observed<Bool>,
        weakest: Observed<Bool>
    ) throws {
        let code = try #require(Self.code)
        let actor = ActorID()
        let session = SessionID()
        let bursts = try BurstGrouper.group([
            Flow.ended(Self.agent(actor, session, running: first), code, from: 0, to: 1),
            Flow.ended(Self.agent(actor, session, running: second), code, from: 2, to: 3),
        ])
        #expect(bursts.first?.subject.basis.sessionRootRunning == weakest)
    }

    @Test func `a path rule is weaker than a signature, and the burst names the actor as that record did`() throws {
        let code = try #require(Self.code)
        let actor = ActorID()
        let session = SessionID()
        let signed = try Self.agent(actor, session)
        let located = try Self.agent(actor, session, rule: .executablePath, name: "Cursor")
        let elsewhere = try Self.agent(actor, session, rule: .executablePath, name: "Codex")
        let bursts = try BurstGrouper.group([
            Flow.ended(signed, code, from: 0, to: 1),
            Flow.ended(located, code, from: 2, to: 3),
            Flow.ended(elsewhere, code, from: 4, to: 5),
            Flow.ended(signed, code, from: 6, to: 7),
        ])
        #expect(bursts.count == 1)
        #expect(bursts.first?.subject.basis.rule == .executablePath)
        #expect(bursts.first?.subject.name == located.name)
    }

    @Test func `no burst shows a subject, destination or line that is not its key's`() throws {
        let code = try #require(Self.code)
        let app = try Subjects.observed("app-a")
        let other = try Subjects.observed("app-b")
        let named = try Places.host("files.drop.example")
        let moving = ConnectionID()
        var grouper = BurstGrouper()
        try grouper.apply([
            .connection(Flow.record(moving, subject: app, destination: code, firstSeen: 0)),
            Flow.ended(app, code, from: 1, to: 2),
            .connection(Flow.record(moving, subject: other, destination: named, firstSeen: 0, lastSeen: 3)),
            .connection(Flow.record(
                moving,
                subject: other,
                destination: named,
                firstSeen: 0,
                lastSeen: 4,
                verdict: .stop,
                reason: .lockdown
            )),
        ])
        for state in grouper.states.all {
            let burst = state.burst(talking: nil)
            #expect(BurstKey(subject: burst.subject, destination: burst.destination, line: burst.line) == state.key)
        }
    }

    @Test func `a connection that moves keeps a stricter line than its record says, with its reason and its hold`(
    ) throws {
        let code = try #require(Self.code)
        let app = try Subjects.observed("app-a")
        let other = try Subjects.observed("app-b")
        let hold = HoldFacts(id: HoldID(), attempted: .known(70), outcome: .allowedOnce)
        let stopped = ConnectionID()
        let held = ConnectionID()
        func record(
            _ id: ConnectionID,
            _ subject: Subject,
            at time: Double,
            reason: ReasonCode? = nil,
            hold: HoldFacts? = nil
        ) throws -> BurstGrouper.Input {
            try .connection(Flow.record(
                id,
                subject: subject,
                destination: code,
                firstSeen: 0,
                lastSeen: time,
                verdict: reason == nil ? .pass : .stop,
                reason: reason,
                hold: hold
            ))
        }
        let bursts = try BurstGrouper.group([
            record(stopped, app, at: 0, reason: .lockdown),
            record(held, app, at: 0, hold: hold),
            record(stopped, other, at: 1, reason: .pausedActor),
            record(held, other, at: 2),
        ])
        try #require(bursts.count == 4, "\(outline(bursts))")
        #expect(bursts.map(\.subject.id) == [app.id, app.id, other.id, other.id])
        #expect(bursts.map(\.connections) == [0, 0, 1, 1])
        #expect(bursts[2].line == .stopped(reason: .lockdown))
        #expect(bursts[3].line == .held(Burst.Hold(
            id: hold.id,
            outcome: .allowedOnce,
            attempted: .known(70),
            gapInside: false
        )))
    }
}

extension BurstKey {
    /// The key a burst's own facts give: what every burst's key must be.
    init(subject: SightExplain.Subject, destination: SightExplain.Destination, line: Burst.Line) {
        let kind: BurstKey.Line = switch line {
        case .flowing: .flowing
        case let .held(hold): .held(hold.id)
        case let .stopped(reason): .stopped(reason)
        }
        self.init(
            subject: BurstKey.Subject(subject),
            destination: BurstKey.Destination(destination.naming),
            line: kind
        )
    }
}
