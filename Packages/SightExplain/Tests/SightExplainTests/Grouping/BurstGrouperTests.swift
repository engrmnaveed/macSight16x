// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What joins a burst, what seals it, and what it counts.
struct BurstGrouperTests {
    static let app = try? Subjects.observed("app-a")
    static let code = try? Places.service("code-host", host: "api.code.example")

    static func parts() throws -> (Subject, Destination) {
        try (#require(app), #require(code))
    }

    // MARK: Joining: Q and M

    @Test func `connections to one destination close together are one burst`() throws {
        let (app, code) = try Self.parts()
        let bursts = try BurstGrouper.group([
            Flow.ended(app, code, from: 0, to: 2),
            Flow.ended(app, code, from: 10, to: 12),
            Flow.ended(app, code, from: 30, to: 31),
            Marks.watermark(200),
        ])
        #expect(bursts.count == 1, "\(outline(bursts))")
        let burst = try #require(bursts.first)
        #expect(burst.connections == 3)
        #expect(burst.bytes == .known(ByteCounts(sent: 300, received: 600)))
        #expect(burst.seal == Burst.Seal(reason: .quiet, time: Clock.at(91)))
        #expect(burst.isClosed)
    }

    @Test(arguments: [(60.0, 1), (60.001, 2)])
    func `a connection joins when first seen no more than Q after the last activity`(gap: Double, count: Int) throws {
        let (app, code) = try Self.parts()
        let bursts = try BurstGrouper.group([
            Flow.ended(app, code, from: 0, to: 5),
            Flow.ended(app, code, from: 5 + gap, to: 6 + gap),
        ])
        #expect(bursts.count == count, "\(outline(bursts))")
        if count == 2 {
            #expect(bursts.first?.seal == Burst.Seal(reason: .quiet, time: Clock.at(65)))
        }
    }

    @Test(arguments: [(599.999, 1), (600.0, 2)])
    func `a connection joins only less than M after the first sighting`(last: Double, count: Int) throws {
        let (app, code) = try Self.parts()
        var inputs = try stride(from: 0.0, to: 590, by: 30).map { try Flow.ended(app, code, from: $0, to: $0 + 1) }
        try inputs.append(Flow.ended(app, code, from: last, to: last + 1))
        let bursts = BurstGrouper.group(inputs)
        #expect(bursts.count == count, "\(outline(bursts))")
        if count == 2 {
            #expect(bursts.first?.seal == Burst.Seal(reason: .span, time: Clock.at(600)))
        }
    }

    @Test func `an open connection keeps its burst taking connections past Q, but not past M`() throws {
        let (app, code) = try Self.parts()
        let long = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(long, subject: app, destination: code, firstSeen: 0)),
            Flow.ended(app, code, from: 300, to: 301),
            Flow.ended(app, code, from: 700, to: 701),
            Marks.watermark(800),
        ])
        #expect(bursts.count == 2, "\(outline(bursts))")
        #expect(bursts.first?.connections == 2)
        #expect(bursts.first?.seal == Burst.Seal(reason: .span, time: Clock.at(600)))
        #expect(bursts.first?.isClosed == false)
        #expect(bursts.last?.connections == 1)
    }

    @Test func `quiet is counted only once the watermark has read the connection stream more than Q past it`() throws {
        let (app, code) = try Self.parts()
        var grouper = BurstGrouper()
        try grouper.apply([Flow.ended(app, code, from: 0, to: 10)])
        // A connection first seen exactly Q after the last activity would still join (W5).
        #expect(grouper.apply([Marks.watermark(70)]).isEmpty)
        let unread = Watermark(
            connections: .unknown(.notReported),
            processes: .known(Clock.at(500)),
            now: Clock.at(500)
        )
        #expect(grouper.apply([.watermark(unread)]).isEmpty)
        #expect(grouper.bursts.first?.seal == nil)
        let closed = grouper.apply([Marks.watermark(70.001)])
        #expect(closed.map(\.seal) == [Burst.Seal(reason: .quiet, time: Clock.at(70))])
        #expect(grouper.bursts.isEmpty)
    }

    // MARK: Keys

    @Test func `the subject is its session with its actor`() throws {
        let code = try #require(Self.code)
        let actor = ActorID()
        func session() throws -> Subject {
            try Subject(
                id: actor,
                session: SessionID(),
                kind: .bot,
                name: .observed(ObservedString("bot-a")),
                basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: .known(true))
            )
        }
        let first = try session()
        let named = try Subjects.observed("bot-a")
        let bursts = try BurstGrouper.group([
            Flow.ended(first, code, from: 0, to: 1),
            Flow.ended(session(), code, from: 2, to: 3),
            Flow.ended(named, code, from: 4, to: 5),
            Flow.ended(Subjects.observed("bot-a"), code, from: 6, to: 7),
            Flow.ended(first, code, from: 8, to: 9),
        ])
        // Two sessions of one actor, and two actors that share a name, are four subjects.
        #expect(bursts.map(\.connections) == [2, 1, 1, 1])
    }

    @Test func `a service is one destination whatever host led to it, and hosts differ by their bytes`() throws {
        let app = try #require(Self.app)
        let bursts = try BurstGrouper.group([
            Flow.ended(app, Places.service("code-host", host: "api.code.example"), from: 0, to: 1),
            Flow.ended(app, Places.service("code-host", host: "objects.code.example"), from: 2, to: 3),
            Flow.ended(app, Places.service("code-host"), from: 4, to: 5),
            Flow.ended(app, Places.host("api.code.example"), from: 6, to: 7),
            Flow.ended(app, Places.host("API.code.example"), from: 8, to: 9),
            Flow.ended(app, Places.service("other-host", host: "api.code.example"), from: 10, to: 11),
        ])
        #expect(bursts.map(\.connections) == [3, 2, 1])
        let service = try #require(bursts.first)
        #expect(service.hosts.named.map(\.untrusted) == ["api.code.example", "objects.code.example"])
        #expect(service.hosts.notNamed == 1)
    }

    @Test func `an address is keyed with why it has no name, and a claimed name is never part of a key`() throws {
        let app = try #require(Self.app)
        let address = InternetAddress.ipv4(203, 0, 113, 42)
        let mapped = InternetAddress.ipv6(high: 0, low: 0x0000_FFFF_CB00_712A)
        let bursts = try BurstGrouper.group([
            Flow.ended(app, Places.address(address, claim: "files.drop.example"), from: 0, to: 1),
            Flow.ended(app, Places.address(address, claim: "code.example"), from: 2, to: 3),
            Flow.ended(app, Places.address(mapped), from: 4, to: 5),
            Flow.ended(app, Places.address(address, .notCovered), from: 6, to: 7),
            Flow.ended(app, Places.address(.ipv4(203, 0, 113, 43), claim: "files.drop.example"), from: 8, to: 9),
            Flow.ended(app, Places.host("files.drop.example"), from: 10, to: 11),
        ])
        #expect(bursts.map(\.connections) == [3, 1, 1, 1])
        #expect(bursts.first?.hosts.notNamed == 3)
        #expect(bursts.first?.destination.claim?.host.untrusted == "files.drop.example")
    }

    @Test func `this Mac is keyed by its port`() throws {
        let app = try #require(Self.app)
        let bursts = try BurstGrouper.group([
            Flow.ended(app, Places.thisMac(5432), from: 0, to: 1),
            Flow.ended(app, Places.thisMac(5432), from: 2, to: 3),
            Flow.ended(app, Places.thisMac(3000), from: 4, to: 5),
        ])
        #expect(bursts.map(\.connections) == [2, 1])
    }
}

/// Classes of line: flowing, each hold, and stopped for each reason.
extension BurstGrouperTests {
    @Test func `pass, note and no verdict flow together; holds and stop reasons each have a line`() throws {
        let (app, code) = try Self.parts()
        let first = HoldFacts(id: HoldID(), attempted: .known(500), outcome: .waiting)
        let second = HoldFacts(id: HoldID(), attempted: .known(700), outcome: .waiting)
        func flow(
            _ time: Double,
            _ verdict: Verdict?,
            _ reason: ReasonCode? = nil,
            _ hold: HoldFacts? = nil
        ) throws -> BurstGrouper.Input {
            try .connection(Flow.record(
                subject: app,
                destination: code,
                firstSeen: time,
                end: time + 1,
                verdict: verdict,
                reason: reason,
                hold: hold
            ))
        }
        let bursts = try BurstGrouper.group([
            flow(0, .pass), flow(1, .note, .inScopeNew), flow(2, nil),
            flow(3, .stop, .lockdown), flow(4, .stop, .never), flow(5, .stop, .lockdown),
            flow(6, .hold, .scored, first), flow(7, .hold, .scored, second), flow(8, .hold, .scored, first),
        ])
        try #require(bursts.count == 5, "\(outline(bursts))")
        #expect(bursts.map(\.line.kind) == ["flowing", "stopped (10)", "stopped (9)", "held", "held"])
        #expect(bursts.map(\.connections) == [3, 2, 1, 2, 1])
        #expect(bursts[3].line == .held(Burst.Hold(
            id: first.id,
            outcome: .waiting,
            attempted: .known(1000),
            gapInside: false
        )))
    }

    @Test func `a flowing connection that is held moves to the hold's line, which keeps it as the hold ends`() throws {
        let (app, code) = try Self.parts()
        let upload = ConnectionID()
        let hold = HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: .waiting)
        let kept = HoldFacts(id: hold.id, attempted: .known(1_200_000), outcome: .keptStoppedByYou)
        var grouper = BurstGrouper()
        try grouper.apply([
            Flow.ended(app, code, from: 0, to: 1),
            .connection(Flow.record(upload, subject: app, destination: code, firstSeen: 2)),
        ])
        try grouper.apply([.connection(Flow.record(
            upload, subject: app, destination: code, firstSeen: 2, lastSeen: 5, verdict: .hold, hold: hold
        ))])
        #expect(grouper.bursts.map(\.connections) == [1, 1])
        #expect(grouper.bursts.last?.line == .held(Burst.Hold(
            id: hold.id,
            outcome: .waiting,
            attempted: .known(1_200_000),
            gapInside: false
        )))
        // Placed at the moment of the hold, which is not when the connection started; the flowing line keeps its time.
        #expect(grouper.bursts.map(\.firstSighting) == [
            Burst.Sighting(time: Clock.at(0), isStart: true),
            Burst.Sighting(time: Clock.at(5), isStart: false),
        ])
        let closed = try grouper.apply([
            .connection(Flow.record(
                upload, subject: app, destination: code, firstSeen: 2, end: 30, verdict: .stop, hold: kept
            )),
            Marks.watermark(100),
        ])
        #expect(closed.count == 2)
        #expect(closed.last?.line == .held(Burst.Hold(
            id: hold.id,
            outcome: .keptStoppedByYou,
            attempted: .known(1_200_000),
            gapInside: false
        )))
        #expect(closed.last?.connections == 1)
    }

    @Test func `a flowing connection that is stopped moves to a stopped line, and one held again to the new hold`(
    ) throws {
        let (app, code) = try Self.parts()
        let cut = ConnectionID()
        let twice = ConnectionID()
        let first = HoldFacts(id: HoldID(), attempted: .known(10), outcome: .allowedOnce)
        let second = HoldFacts(id: HoldID(), attempted: .known(20), outcome: .waiting)
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(cut, subject: app, destination: code, firstSeen: 0)),
            .connection(Flow.record(
                cut,
                subject: app,
                destination: code,
                firstSeen: 0,
                end: 4,
                verdict: .stop,
                reason: .pausedActor
            )),
            .connection(Flow.record(
                twice,
                subject: app,
                destination: code,
                firstSeen: 5,
                verdict: .pass,
                hold: first
            )),
            .connection(Flow.record(
                twice,
                subject: app,
                destination: code,
                firstSeen: 5,
                lastSeen: 9,
                verdict: .hold,
                hold: second
            )),
        ])
        try #require(bursts.count == 4, "\(outline(bursts))")
        #expect(bursts.map(\.line.kind) == ["flowing", "stopped (1)", "held", "held"])
        // The flowing line and the first hold's line keep their identity with no connection left in them.
        #expect(bursts.map(\.connections) == [0, 1, 0, 1])
        #expect(bursts[0].bytes == .unknown(.notReported))
        #expect(bursts[2].line == .held(Burst.Hold(
            id: first.id,
            outcome: .allowedOnce,
            attempted: .unknown(.notReported),
            gapInside: false
        )))
    }
}
