// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Who a limit seals (the lead's ruling W3): the oldest candidate of the subject with the most open bursts, and never a
/// held line with an open connection.
extension BurstGrouperLimitTests {
    @Test func `a flood by other subjects at the limit in all seals the flooders' lines, never the victim's`() throws {
        let victim = try Subjects.observed("victim")
        let code = try Places.service("code-host", host: "api.code.example")
        let drop = try Places.host("files.drop.example")
        let hold = HoldFacts(id: HoldID(), attempted: .known(600), outcome: .waiting)
        var grouper = BurstGrouper()
        try grouper.apply([
            .connection(Flow.record(subject: victim, destination: code, firstSeen: 0)),
            .connection(Flow.record(subject: victim, destination: drop, firstSeen: 1, verdict: .hold, hold: hold)),
        ])
        var flood: [BurstGrouper.Input] = []
        for hostile in 0 ..< 64 {
            let subject = try Subjects.observed("hostile-\(hostile)")
            for host in 0 ..< 64 {
                let start = 2 + Double(hostile * 64 + host) / 10000
                try flood.append(Flow.ended(subject, Places.host("h\(hostile)-\(host).example"), from: start, to: 2.5))
            }
        }
        grouper.apply(flood)
        try grouper.apply([
            .connection(Flow.record(subject: victim, destination: code, firstSeen: 3)),
            .connection(Flow.record(subject: victim, destination: drop, firstSeen: 3.5, verdict: .hold, hold: hold)),
        ])
        let lines = grouper.bursts.filter { $0.subject.id == victim.id }
        #expect(lines.map(\.connections) == [2, 2], "\(outline(lines))")
        #expect(lines.allSatisfy { $0.seal == nil })
        #expect(grouper.open.count == BurstGrouper.Configuration.standard.openBursts)
    }

    @Test func `at the limit in all, the subject with the most open bursts loses its oldest, ties to the earliest`(
    ) throws {
        let apps = try (0 ..< 3).map { try Subjects.observed("app-\($0)") }
        var grouper = BurstGrouper(configuration: Self.configuration(perSubject: 64, inAll: 5))
        try grouper.apply([
            Flow.ended(apps[1], Self.place(1), from: 5, to: 6),
            Flow.ended(apps[0], Self.place(2), from: 10, to: 11),
            Flow.ended(apps[0], Self.place(3), from: 12, to: 13),
            Flow.ended(apps[0], Self.place(4), from: 14, to: 15),
            Flow.ended(apps[1], Self.place(5), from: 16, to: 17),
        ])
        // app-0 has three open, app-1 two with the oldest of all: app-0 loses its oldest.
        var closed = try grouper.apply([Flow.ended(apps[2], Self.place(6), from: 18, to: 19)])
        #expect(closed.map(\.firstSighting.time) == [Clock.at(10)])
        // app-0 and app-1 now have two each: the earlier first sighting goes.
        closed = try grouper.apply([Flow.ended(apps[2], Self.place(7), from: 20, to: 21)])
        #expect(closed.map(\.firstSighting.time) == [Clock.at(5)])
        // app-0 two (the older from 12), app-1 one, app-2 two (from 18): app-0's goes.
        closed = try grouper.apply([Flow.ended(apps[1], Self.place(8), from: 22, to: 23)])
        #expect(closed.map(\.firstSighting.time) == [Clock.at(12)])
    }

    @Test func `between equal subjects and equal first sightings, the burst opened first goes`() throws {
        let apps = try (0 ..< 3).map { try Subjects.observed("app-\($0)") }
        var grouper = BurstGrouper(configuration: Self.configuration(perSubject: 64, inAll: 2))
        try grouper.apply([
            Flow.ended(apps[1], Self.place(1), from: 10, to: 11),
            Flow.ended(apps[0], Self.place(2), from: 10, to: 11),
        ])
        let first = try #require(grouper.bursts.first)
        let closed = try grouper.apply([Flow.ended(apps[2], Self.place(3), from: 12, to: 13)])
        #expect(closed.map(\.id) == [first.id])
    }

    @Test func `a cap never seals a held line with an open connection, and seals nothing when none other is open`(
    ) throws {
        let app = try Subjects.observed("app-a")
        func hold(_ index: Int, at time: Double) throws -> BurstGrouper.Input {
            try .connection(Flow.record(
                subject: app,
                destination: Self.place(index),
                firstSeen: time,
                verdict: .hold,
                hold: HoldFacts(id: HoldID(), attempted: .known(1), outcome: .waiting)
            ))
        }
        var perSubject = BurstGrouper(configuration: Self.configuration(perSubject: 1, inAll: 100))
        #expect(try perSubject.apply([hold(1, at: 0), hold(2, at: 1), hold(3, at: 2)]).isEmpty)
        #expect(perSubject.bursts.map(\.seal) == [nil, nil, nil])
        var inAll = BurstGrouper(configuration: Self.configuration(perSubject: 64, inAll: 2))
        #expect(try inAll.apply([hold(1, at: 0), hold(2, at: 1), hold(3, at: 2)]).isEmpty)
        #expect(inAll.bursts.map(\.seal) == [nil, nil, nil])
        // A flowing burst is a candidate where the held lines are not, however recent it is.
        let closed = try inAll.apply([Flow.ended(app, Self.place(4), from: 3, to: 4), hold(5, at: 5)])
        #expect(closed.map(\.firstSighting.time) == [Clock.at(3)])
        #expect(inAll.bursts.count == 4)
    }

    @Test(arguments: [true, false])
    func `a held line is a candidate again once nothing in it is open, and not once something is again`(
        endsFirst: Bool
    ) throws {
        let apps = try (0 ..< 4).map { try Subjects.observed("app-\($0)") }
        let hold = HoldFacts(id: HoldID(), attempted: .known(1), outcome: .waiting)
        func held(_ id: ConnectionID, at time: Double, end: Double? = nil) throws -> BurstGrouper.Input {
            try .connection(Flow.record(
                id,
                subject: apps[0],
                destination: Self.place(0),
                firstSeen: time,
                end: end,
                verdict: .hold,
                hold: hold
            ))
        }
        let first = ConnectionID()
        var grouper = BurstGrouper(configuration: Self.configuration(perSubject: 64, inAll: 3))
        try grouper.apply([
            held(first, at: 0, end: endsFirst ? 1 : nil),
            Flow.ended(apps[1], Self.place(1), from: 2, to: 2.5),
            Flow.ended(apps[1], Self.place(2), from: 3, to: 3.5),
        ])
        // app-1 has the most open: it loses its oldest, and app-0's held line is read as it stands now.
        var closed = try grouper.apply([Flow.ended(apps[2], Self.place(3), from: 4, to: 4.5)])
        #expect(closed.map(\.firstSighting.time) == [Clock.at(2)])
        // Then the held line has an open connection again, or none any more.
        try grouper.apply([endsFirst ? held(ConnectionID(), at: 5) : held(first, at: 0, end: 5)])
        closed = try grouper.apply([Flow.ended(apps[3], Self.place(4), from: 6, to: 6.5)])
        let line = grouper.bursts.first { $0.subject.id == apps[0].id }
        if endsFirst {
            #expect(closed.map(\.firstSighting.time) == [Clock.at(3)])
            #expect(line?.seal == nil)
        } else {
            #expect(closed.map(\.line.kind) == ["held"])
            #expect(line == nil)
        }
    }

    @Test func `a held line with nothing open is a candidate, sealed and closed at once`() throws {
        let app = try Subjects.observed("app-a")
        let hold = HoldFacts(id: HoldID(), attempted: .known(1), outcome: .keptStoppedByYou)
        var grouper = BurstGrouper(configuration: Self.configuration(perSubject: 64, inAll: 2))
        try grouper.apply([
            .connection(Flow.record(subject: app, destination: Self.place(1), firstSeen: 0, end: 1, hold: hold)),
            Flow.ended(app, Self.place(2), from: 2, to: 3),
        ])
        let closed = try grouper.apply([Flow.ended(app, Self.place(3), from: 4, to: 5)])
        #expect(closed.map(\.line.kind) == ["held"])
        #expect(closed.first?.seal == Burst.Seal(reason: .limit, time: Clock.at(4)))
    }
}
