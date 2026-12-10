// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What happens at each limit: the oldest open burst is sealed, nothing is dropped, and memory stays bounded.
struct BurstGrouperLimitTests {
    static func configuration(perSubject: Int, inAll: Int) -> BurstGrouper.Configuration {
        BurstGrouper.Configuration(
            quiet: .seconds(60),
            span: .seconds(600),
            openBurstsPerSubjectAndClass: perSubject,
            openBursts: inAll,
            tools: 4,
            hosts: 8,
            talkingAllowance: .seconds(2)
        )
    }

    static func place(_ index: Int) throws -> Destination {
        try Places.host("h\(index).code.example")
    }

    @Test func `one burst past the limit for a subject and class seals that subject's oldest`() throws {
        let app = try Subjects.observed("app-a")
        let other = try Subjects.observed("app-b")
        let hold = HoldFacts(id: HoldID(), attempted: .known(1), outcome: .waiting)
        var grouper = BurstGrouper(configuration: Self.configuration(perSubject: 3, inAll: 100))
        try grouper.apply([
            Flow.ended(other, Self.place(0), from: 0, to: 1),
            Flow.ended(app, Self.place(1), from: 2, to: 3),
            Flow.ended(app, Self.place(2), from: 4, to: 5),
            Flow.ended(app, Self.place(3), from: 6, to: 7),
            .connection(Flow.record(
                subject: app,
                destination: Self.place(9),
                firstSeen: 7.5,
                verdict: .hold,
                hold: hold
            )),
        ])
        let closed = try grouper.apply([Flow.ended(app, Self.place(4), from: 8, to: 9)])
        #expect(closed.map(\.firstSighting.time) == [Clock.at(2)])
        #expect(closed.first?.seal == Burst.Seal(reason: .limit, time: Clock.at(8)))
        #expect(grouper.bursts.count == 5)
        #expect(grouper.bursts.allSatisfy { $0.seal == nil })
    }

    @Test func `one burst past the limit in all seals the one first seen earliest, whenever it opened`() throws {
        let apps = try (0 ..< 4).map { try Subjects.observed("app-\($0)") }
        var grouper = BurstGrouper(configuration: Self.configuration(perSubject: 64, inAll: 3))
        try grouper.apply([
            Flow.ended(apps[0], Self.place(0), from: 10, to: 11),
            Flow.ended(apps[1], Self.place(1), from: 12, to: 13),
            Flow.ended(apps[2], Self.place(2), from: 14, to: 15),
        ])
        // Reported late, first seen before the others: it joins the second burst, which is now the oldest.
        try grouper.apply([Flow.ended(apps[1], Self.place(1), from: 5, to: 6)])
        let closed = try grouper.apply([Flow.ended(apps[3], Self.place(3), from: 16, to: 17)])
        #expect(closed.map(\.firstSighting.time) == [Clock.at(5)])
        #expect(closed.map(\.connections) == [2])
        #expect(grouper.open.count == 3)
    }

    @Test func `a subject's oldest is the one first seen earliest, whenever it opened`() throws {
        let app = try Subjects.observed("app-a")
        var grouper = BurstGrouper(configuration: Self.configuration(perSubject: 2, inAll: 100))
        try grouper.apply([
            Flow.ended(app, Self.place(1), from: 10, to: 11),
            Flow.ended(app, Self.place(2), from: 12, to: 13),
        ])
        // Reported late, first seen before the others: it joins the second burst, which is now the subject's oldest.
        try grouper.apply([Flow.ended(app, Self.place(2), from: 5, to: 6)])
        let closed = try grouper.apply([Flow.ended(app, Self.place(3), from: 16, to: 17)])
        #expect(closed.map(\.firstSighting.time) == [Clock.at(5)])
        #expect(closed.first?.seal?.reason == .limit)
    }

    @Test func `at the limits, a held line, a stopped line and a first contact each still have a burst`() throws {
        let app = try Subjects.observed("app-a")
        let hold = HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: .waiting)
        let first = try ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true))
        var inputs = try (0 ..< 50).map { try Flow.ended(app, Self.place($0), from: Double($0), to: Double($0) + 0.5) }
        try inputs += [
            .connection(Flow.record(
                subject: app,
                destination: Self.place(100),
                firstSeen: 60,
                verdict: .hold,
                hold: hold
            )),
            .connection(Flow.record(
                subject: app,
                destination: Self.place(101),
                firstSeen: 61,
                end: 61,
                verdict: .stop,
                reason: .never
            )),
            .connection(Flow.record(
                subject: app,
                destination: Self.place(102),
                firstSeen: 62,
                end: 63,
                firstContact: first
            )),
        ]
        try inputs += (0 ..< 50).map {
            try Flow.ended(app, Self.place(200 + $0), from: 64 + Double($0), to: 64.5 + Double($0))
        }
        let bursts = BurstGrouper.group(inputs, configuration: Self.configuration(perSubject: 1, inAll: 2))
        #expect(bursts.count == 103)
        #expect(bursts.reduce(0) { $0 + $1.connections } == 103)
        #expect(bursts.contains { $0.line == .held(Burst.Hold(
            id: hold.id,
            outcome: .waiting,
            attempted: .known(1_200_000),
            gapInside: false
        )) })
        #expect(bursts.contains { $0.line == .stopped(reason: .never) })
        #expect(bursts.contains { $0.firstContact.forActor == .known(true) })
    }

    @Test func `under a flood of subjects, destinations and tools, what the grouper keeps stays bounded`() throws {
        let configuration = BurstGrouper.Configuration.standard
        let subjects = try (0 ..< 150).map { try Subjects.observed("app-\($0)") }
        let places = try (0 ..< 400).map { try Self.place($0) }
        let tools = (0 ..< 40).map { ConnectionActivity.Tool.named(ObservedString("tool-\($0)")) }
        var grouper = BurstGrouper(configuration: configuration)
        var seen = 0
        var counted = 0
        for second in 0 ..< 60 {
            let inputs = try (0 ..< 500).map { offset in
                let index = second * 500 + offset
                let start = Double(second) + Double(offset) / 1000
                return try BurstGrouper.Input.connection(Flow.record(
                    subject: subjects[index % 150],
                    destination: places[(index * 7) % 400],
                    tool: tools[(index * 13) % 40],
                    firstSeen: start,
                    end: start + 0.2
                ))
            }
            seen += inputs.count
            counted += grouper.apply(inputs + [Marks.watermark(Double(second) + 0.5)]).reduce(0) { $0 + $1.connections }
            #expect(grouper.open.count <= configuration.openBursts)
            #expect(grouper.groups.values.allSatisfy { $0.count <= configuration.openBurstsPerSubjectAndClass })
            #expect(grouper.states.count <= grouper.open.count + grouper.index.count)
            #expect(grouper.spanQueue.count <= 2 * configuration.openBursts + 65)
            #expect(grouper.quietQueue.count <= 2 * configuration.openBursts + 65)
            #expect(grouper.states.all.allSatisfy { $0.tools.kept.count <= configuration.tools })
        }
        counted += grouper.bursts.reduce(0) { $0 + $1.connections }
        #expect(counted == seen)
    }

    @Test func `a connection past the open-connection limit is counted, not followed, and its burst has no amount`(
    ) throws {
        let app = try Subjects.observed("app-a")
        let code = try Places.service("code-host", host: "api.code.example")
        let inputs = try (0 ... BurstGrouper.openConnectionLimit).map { index in
            try BurstGrouper.Input.connection(Flow.record(
                subject: app,
                destination: code,
                firstSeen: Double(index) / 1000
            ))
        }
        var grouper = BurstGrouper()
        grouper.apply(inputs)
        #expect(grouper.index.count == BurstGrouper.openConnectionLimit)
        let burst = try #require(grouper.bursts.first)
        #expect(burst.connections == BurstGrouper.openConnectionLimit + 1)
        #expect(burst.untracked == 1)
        #expect(burst.openConnections == BurstGrouper.openConnectionLimit)
        #expect(burst.bytes == .unknown(.notReported))
    }

    @Test func `the later record of a connection not followed counts it twice, so the burst never has an amount`(
    ) throws {
        let app = try Subjects.observed("app-a")
        let code = try Places.service("code-host", host: "api.code.example")
        let ids = (0 ... BurstGrouper.openConnectionLimit).map { _ in ConnectionID() }
        func record(_ index: Int, ended: Bool) throws -> BurstGrouper.Input {
            let start = Double(index) / 1000
            return try .connection(Flow.record(
                ids[index],
                subject: app,
                destination: code,
                firstSeen: start,
                end: ended ? 10 + start : nil
            ))
        }
        var grouper = BurstGrouper()
        try grouper.apply(ids.indices.map { try record($0, ended: false) })
        try grouper.apply(ids.indices.map { try record($0, ended: true) })
        let burst = try #require(grouper.bursts.first)
        // Every connection has ended, and each was counted with known bytes, but one of them twice.
        #expect(burst.openConnections == 0)
        #expect(burst.untracked == 1)
        #expect(burst.connections == BurstGrouper.openConnectionLimit + 2)
        #expect(burst.bytes == .unknown(.notReported))
    }
}
