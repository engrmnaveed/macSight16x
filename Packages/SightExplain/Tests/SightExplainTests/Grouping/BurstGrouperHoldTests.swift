// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// One hold, one line (the lead's ruling W2 on the review of M2-10's grouping): the plan's "one line per hold id, and
/// flows joined to that hold join it".
struct BurstGrouperHoldTests {
    static let app = try? Subjects.observed("app-a")
    static let drop = try? Places.host("files.drop.example")

    static func parts() throws -> (Subject, Destination) {
        try (#require(app), #require(drop))
    }

    /// A new hold, waiting, for 600 bytes.
    static func hold() -> HoldFacts {
        HoldFacts(id: HoldID(), attempted: .known(600), outcome: .waiting)
    }

    static func held(
        _ hold: HoldFacts,
        id: ConnectionID = ConnectionID(),
        firstSeen: Double,
        lastSeen: Double? = nil,
        end: Double? = nil
    ) throws -> BurstGrouper.Input {
        let (app, drop) = try parts()
        return try .connection(Flow.record(
            id,
            subject: app,
            destination: drop,
            firstSeen: firstSeen,
            lastSeen: lastSeen,
            end: end,
            verdict: .hold,
            reason: .scored,
            hold: hold
        ))
    }

    static func lines(_ bursts: [Burst]) -> [Burst] {
        bursts.filter {
            if case .held = $0.line {
                true
            } else {
                false
            }
        }
    }

    @Test func `a hold on a connection open longer than M is one line, from the moment of the hold`() throws {
        let (app, drop) = try Self.parts()
        let hold = Self.hold()
        let pooled = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(pooled, subject: app, destination: drop, firstSeen: 0)),
            Self.held(hold, id: pooled, firstSeen: 0, lastSeen: 601),
            Self.held(hold, firstSeen: 602),
        ])
        let lines = Self.lines(bursts)
        #expect(lines.count == 1, "\(outline(bursts))")
        #expect(lines.first?.connections == 2)
        #expect(lines.first?.seal == nil)
        #expect(lines.first?.firstSighting == Burst.Sighting(time: Clock.at(601), isStart: false))
    }

    @Test func `a held line with an open connection is never sealed for its span`() throws {
        let hold = Self.hold()
        let bursts = try BurstGrouper.group([
            Self.held(hold, firstSeen: 0),
            Self.held(hold, firstSeen: 700),
            Marks.watermark(1300),
            Self.held(hold, firstSeen: 1301, end: 1302),
        ])
        #expect(bursts.count == 1, "\(outline(bursts))")
        #expect(bursts.first?.connections == 3)
        #expect(bursts.first?.seal == nil)
    }

    @Test func `a gap while a hold waits does not split its line, which keeps that a gap fell inside it`() throws {
        let hold = Self.hold()
        let bursts = try BurstGrouper.group([
            Self.held(hold, firstSeen: 0),
            Marks.gap(5, 6),
            Self.held(hold, firstSeen: 10),
        ])
        #expect(bursts.count == 1, "\(outline(bursts))")
        #expect(bursts.first?.connections == 2)
        #expect(bursts.first?.seal == nil)
        #expect(bursts.first?.line == .held(Burst.Hold(
            id: hold.id,
            outcome: .waiting,
            attempted: .known(1200),
            gapInside: true
        )))
    }

    @Test func `a gap does not close a held line with nothing open, and its quiet is counted from the gap's end`(
    ) throws {
        let hold = Self.hold()
        var grouper = BurstGrouper()
        try grouper.apply([Self.held(hold, firstSeen: 0, end: 1), Marks.gap(5, 20)])
        #expect(grouper.apply([Marks.watermark(80)]).isEmpty)
        try grouper.apply([Self.held(hold, firstSeen: 79, end: 80)])
        #expect(grouper.bursts.map(\.connections) == [2])
        let closed = grouper.apply([Marks.watermark(140.5)])
        #expect(closed.map(\.seal) == [Burst.Seal(reason: .quiet, time: Clock.at(140))])
        #expect(closed.first?.line == .held(Burst.Hold(
            id: hold.id,
            outcome: .waiting,
            attempted: .known(1200),
            gapInside: true
        )))
    }

    @Test func `a connection first seen before an old gap and held later is placed at the hold, after the gap`(
    ) throws {
        let (app, drop) = try Self.parts()
        let hold = Self.hold()
        let early = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(early, subject: app, destination: drop, firstSeen: 0)),
            Marks.gap(5, 6),
            Marks.watermark(300),
            Self.held(hold, id: early, firstSeen: 0, lastSeen: 400),
            Self.held(hold, firstSeen: 401),
        ])
        let lines = Self.lines(bursts)
        #expect(lines.count == 1, "\(outline(bursts))")
        #expect(lines.first?.connections == 2)
        #expect(lines.first?.seal == nil)
        #expect(lines.first?.firstSighting.time == Clock.at(400))
        #expect(lines.first?.line == .held(Burst.Hold(
            id: hold.id,
            outcome: .waiting,
            attempted: .known(1200),
            gapInside: false
        )))
    }

    @Test func `a late connection to a hold, first seen before a gap already read, joins the hold's line`() throws {
        let hold = Self.hold()
        var grouper = BurstGrouper()
        try grouper.apply([Marks.gap(10, 20), Self.held(hold, firstSeen: 25)])
        try grouper.apply([Self.held(hold, firstSeen: 5, lastSeen: 26)])
        #expect(grouper.bursts.count == 1, "\(outline(grouper.bursts))")
        #expect(grouper.bursts.first?.connections == 2)
        #expect(grouper.bursts.first?.firstSighting.time == Clock.at(5))
        #expect(grouper.bursts.first?.seal == nil)
        if case let .held(line) = grouper.bursts.first?.line {
            #expect(line.gapInside)
        } else {
            Issue.record("not a held line")
        }
    }

    @Test func `once a held line has closed, a later connection with its hold opens a new line, as stated`() throws {
        let hold = Self.hold()
        var grouper = BurstGrouper()
        let closed = try grouper.apply([Self.held(hold, firstSeen: 0, end: 1), Marks.watermark(61.5)])
        #expect(closed.map(\.seal?.reason) == [.quiet])
        try grouper.apply([Self.held(hold, firstSeen: 70)])
        #expect(grouper.bursts.map(\.id) == [BurstID(serial: 2)])
    }

    @Test func `a held connection whose record says stopped, with no hold, stays in its line and keeps its amount`(
    ) throws {
        let (app, drop) = try Self.parts()
        let hold = Self.hold()
        let upload = ConnectionID()
        let bursts = try BurstGrouper.group([
            Self.held(hold, id: upload, firstSeen: 0),
            .connection(Flow.record(
                upload,
                subject: app,
                destination: drop,
                firstSeen: 0,
                lastSeen: 3,
                end: 4,
                verdict: .stop,
                reason: .lockdown
            )),
        ])
        #expect(bursts.count == 1, "\(outline(bursts))")
        #expect(bursts.first?.connections == 1)
        #expect(bursts.first?.line == .held(Burst.Hold(
            id: hold.id,
            outcome: .waiting,
            attempted: .known(600),
            gapInside: false
        )))
    }
}
