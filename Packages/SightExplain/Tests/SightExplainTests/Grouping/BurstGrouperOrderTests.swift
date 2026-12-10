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
        let sealed = try grouper.apply([Flow.ended(app, code, from: 0, to: 1), Marks.watermark(61)])
        #expect(sealed.map(\.seal?.reason) == [.quiet])
        let late = try grouper.apply([Flow.ended(app, code, from: 30, to: 31)])
        #expect(late.isEmpty)
        #expect(grouper.bursts.map(\.connections) == [1])
        #expect(grouper.bursts.first?.id == BurstID(serial: 2))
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
