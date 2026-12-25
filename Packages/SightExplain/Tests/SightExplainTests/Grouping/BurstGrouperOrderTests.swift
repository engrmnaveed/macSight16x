// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What order of arrival the grouper takes: any order within a moment, any order in a batch, moments in time order
/// across calls, and late inputs as stated.
struct BurstGrouperOrderTests {
    /// One moment's inputs: connections to several keys, a stopped one, a gap starting at it and the watermark.
    static func moment() throws -> [BurstGrouper.Input] {
        let apps = try (0 ..< 3).map { try Subjects.observed("app-\($0)") }
        let places = try (0 ..< 3).map { try Places.host("h\($0).code.example") }
        var inputs = try (0 ..< 12).map { index in
            try BurstGrouper.Input.connection(Flow.record(
                subject: apps[index % 3],
                destination: places[index / 4],
                firstSeen: 10,
                end: index.isMultiple(of: 2) ? 10 : nil,
                verdict: index == 5 ? .stop : nil
            ))
        }
        try inputs += [Marks.gap(10, 12), Marks.watermark(10)]
        return inputs
    }

    @Test func `the inputs of one moment give the same bursts in any order`() throws {
        let inputs = try Self.moment()
        let tight = BurstGrouper.Configuration(
            quiet: .seconds(60), span: .seconds(600), openBurstsPerSubjectAndClass: 2, openBursts: 5, tools: 4,
            hosts: 8, talkingAllowance: .seconds(2)
        )
        let expected = BurstGrouper.group(inputs, configuration: tight)
        var generator = SplitMix(seed: 7)
        for _ in 0 ..< 50 {
            let shuffled = inputs.shuffled(using: &generator)
            var grouper = BurstGrouper(configuration: tight)
            let all = (grouper.apply(shuffled) + grouper.bursts).sorted { $0.id < $1.id }
            #expect(all == expected, "\(outline(all))")
        }
    }

    /// Another book of the day is grouped from nothing, and no burst of it has the number of one of the book before.
    @Test func `a grouper after another begins with nothing and numbers on`() throws {
        let inputs = try Self.moment()
        let tight = BurstGrouper.Configuration(
            quiet: .seconds(60), span: .seconds(600), openBurstsPerSubjectAndClass: 2, openBursts: 5, tools: 4,
            hosts: 8, talkingAllowance: .seconds(2)
        )
        var first = BurstGrouper(configuration: tight)
        let before = (first.apply(inputs) + first.bursts).map(\.id)
        var second = BurstGrouper(after: first)
        #expect(second.bursts.isEmpty)
        let after = (second.apply(inputs) + second.bursts).sorted { $0.id < $1.id }
        #expect(after.count == before.count && !after.isEmpty)
        #expect(try #require(before.max()) < #require(after.first).id)
        // But for the numbers they are the bursts of the book read alone, by the same limits.
        let alone = BurstGrouper.group(inputs, configuration: tight)
        #expect(after.map(\.connections) == alone.map(\.connections))
        #expect(after.map(\.seal) == alone.map(\.seal))
    }

    @Test func `a batch in any order gives what calls in time order give`() throws {
        let app = try Subjects.observed("app-a")
        let places = try (0 ..< 4).map { try Places.host("h\($0).code.example") }
        let ids = (0 ..< 20).map { _ in ConnectionID() }
        var calls: [[BurstGrouper.Input]] = []
        for second in 0 ..< 45 {
            var call: [BurstGrouper.Input] = []
            for (index, id) in ids.enumerated() where index * 2 == second {
                try call.append(.connection(Flow.record(
                    id,
                    subject: app,
                    destination: places[index % 4],
                    firstSeen: Double(second * 5)
                )))
            }
            for (index, id) in ids.enumerated() where index * 2 + 1 + index % 3 == second {
                try call.append(.connection(Flow.record(
                    id,
                    subject: app,
                    destination: places[index % 4],
                    firstSeen: Double(index * 10),
                    end: Double(second * 5)
                )))
            }
            call.append(Marks.watermark(Double(second * 5) + 1))
            calls.append(call)
        }
        var grouper = BurstGrouper()
        var incremental = calls.flatMap { grouper.apply($0) }
        incremental += grouper.bursts
        var generator = SplitMix(seed: 11)
        let batch = BurstGrouper.group(calls.flatMap(\.self).shuffled(using: &generator))
        #expect(batch == incremental.sorted { $0.id < $1.id }, "\(outline(batch))\n--\n\(outline(incremental))")
    }

    @Test func `a connection reported after its first sighting joins the burst that was open then`() throws {
        let app = try Subjects.observed("app-a")
        let code = try Places.host("h0.code.example")
        var grouper = BurstGrouper()
        try grouper.apply([Flow.ended(app, code, from: 0, to: 1), Marks.watermark(50)])
        try grouper.apply([Flow.ended(app, code, from: 40, to: 70), Marks.watermark(90)])
        #expect(grouper.bursts.map(\.connections) == [2])
    }

    @Test func `a late connection never opens a sealed burst again`() throws {
        let app = try Subjects.observed("app-a")
        let code = try Places.host("h0.code.example")
        var grouper = BurstGrouper()
        let sealed = try grouper.apply([Flow.ended(app, code, from: 0, to: 1), Marks.watermark(61.5)])
        #expect(sealed.map(\.seal?.reason) == [.quiet])
        let late = try grouper.apply([Flow.ended(app, code, from: 30, to: 31)])
        #expect(late.isEmpty)
        #expect(grouper.bursts.map(\.connections) == [1])
        #expect(grouper.bursts.first?.id == BurstID(serial: 2))
    }

    @Test func `a late connection that would spread a burst over M or more has a burst of its own, sealed`() throws {
        let app = try Subjects.observed("app-a")
        let code = try Places.host("h0.code.example")
        let late = ConnectionID()
        var grouper = BurstGrouper()
        try grouper.apply([
            .connection(Flow.record(subject: app, destination: code, firstSeen: 100)),
            Flow.ended(app, code, from: 690, to: 690),
        ])
        try grouper.apply([
            .connection(Flow.record(late, subject: app, destination: code, firstSeen: 50, lastSeen: 691)),
            Marks.watermark(692),
        ])
        let bursts = grouper.bursts
        #expect(bursts.map(\.connections) == [2, 1], "\(outline(bursts))")
        #expect(bursts.first?.seal == nil)
        #expect(bursts.first?.firstSighting.time == Clock.at(100))
        #expect(bursts.last?.firstSighting.time == Clock.at(50))
        #expect(bursts.last?.seal == Burst.Seal(reason: .span, time: Clock.at(650)))
        // One that keeps every member within M of it joins, and the burst is first seen when it was.
        try grouper.apply([Flow.ended(app, code, from: 91, to: 693)])
        #expect(grouper.bursts.map(\.connections) == [3, 1])
        #expect(grouper.bursts.first?.firstSighting.time == Clock.at(91))
    }

    @Test func `a connection first seen exactly Q after the last activity joins, in calls as in a batch`() throws {
        let app = try Subjects.observed("app-a")
        let code = try Places.host("h0.code.example")
        let inputs = try [
            Flow.ended(app, code, from: 0, to: 0),
            .connection(Flow.record(subject: app, destination: code, firstSeen: 60, end: 61)),
            Marks.watermark(60),
        ]
        var grouper = BurstGrouper()
        let calls = inputs.flatMap { grouper.apply([$0]) } + grouper.bursts
        let batch = BurstGrouper.group(inputs)
        #expect(batch.map(\.connections) == [2], "\(outline(batch))")
        #expect(calls.sorted { $0.id < $1.id } == batch)
    }

    @Test func `a watermark behind time already reached changes nothing`() throws {
        let app = try Subjects.observed("app-a")
        let code = try Places.host("h0.code.example")
        let other = try Places.host("h1.code.example")
        var grouper = BurstGrouper()
        try grouper.apply([
            Flow.ended(app, code, from: 0, to: 0),
            .connection(Flow.record(subject: app, destination: other, firstSeen: 10, lastSeen: 100)),
        ])
        #expect(grouper.apply([Marks.watermark(70)]).isEmpty)
        #expect(grouper.bursts.map(\.seal) == [nil, nil])
        // Time reaches the quiet's end only with the stream: a connection first seen before it still joins.
        try grouper.apply([Flow.ended(app, code, from: 50, to: 101)])
        #expect(grouper.bursts.map(\.connections) == [2, 1])
    }

    @Test func `records of one connection go by their moments, an end last, and otherwise as they came`() throws {
        let app = try Subjects.observed("app-a")
        let code = try Places.host("h0.code.example")
        let id = ConnectionID()
        func record(_ sent: UInt64, end: Double? = nil) throws -> BurstGrouper.Input {
            try .connection(Flow.record(
                id,
                subject: app,
                destination: code,
                bytes: .known(ByteCounts(sent: sent, received: 0)),
                firstSeen: 5,
                end: end
            ))
        }
        let ended = try BurstGrouper.group([record(30, end: 5), record(10)])
        #expect(ended.first?.bytes == .known(ByteCounts(sent: 30, received: 0)))
        var first = BurstGrouper()
        try first.apply([record(10), record(20)])
        var second = BurstGrouper()
        try second.apply([record(20), record(10)])
        #expect(first.bursts.first?.connections == 1)
        #expect(first.index[id]?.share.bytes == .known(ByteCounts(sent: 20, received: 0)))
        #expect(second.index[id]?.share.bytes == .known(ByteCounts(sent: 10, received: 0)))
    }
}

/// A seeded generator, so that a random test can name its seed and be run again with it.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
