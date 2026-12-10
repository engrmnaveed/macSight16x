// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Nothing is joined, closed or called quiet across a gap in observing as if nothing happened in it.
struct BurstGrouperGapTests {
    static let app = try? Subjects.observed("app-a")
    static let other = try? Subjects.observed("app-b")
    static let code = try? Places.service("code-host", host: "api.code.example")

    @Test(arguments: GapReason.allCases)
    func `a gap seals every open burst at its start, and what follows it opens new ones`(reason: GapReason) throws {
        let app = try #require(Self.app)
        let other = try #require(Self.other)
        let code = try #require(Self.code)
        let bursts = try BurstGrouper.group([
            Flow.ended(app, code, from: 0, to: 1),
            Flow.ended(other, code, from: 5, to: 6),
            Marks.gap(10, 20, reason),
            Flow.ended(app, code, from: 21, to: 22),
            Flow.ended(other, code, from: 23, to: 24),
        ])
        try #require(bursts.count == 4, "\(outline(bursts))")
        #expect(bursts.map(\.connections) == [1, 1, 1, 1])
        #expect(bursts[0].seal == Burst.Seal(reason: .gap(reason), time: Clock.at(10)))
        #expect(bursts[1].seal == Burst.Seal(reason: .gap(reason), time: Clock.at(10)))
        #expect(bursts[2].seal == nil)
    }

    @Test func `a burst sealed by a gap closes only once its open connection ends`() throws {
        let app = try #require(Self.app)
        let code = try #require(Self.code)
        let open = ConnectionID()
        var grouper = BurstGrouper()
        try grouper.apply([
            .connection(Flow.record(open, subject: app, destination: code, firstSeen: 0)),
            Marks.gap(10, 20, .sourceFailed),
            Marks.watermark(500),
        ])
        #expect(grouper.bursts.count == 1)
        #expect(grouper.bursts.first?.isClosed == false)
        let closed = try grouper.apply([
            .connection(Flow.record(open, subject: app, destination: code, firstSeen: 0, lastSeen: 20, end: 600)),
        ])
        #expect(closed.map(\.seal) == [Burst.Seal(reason: .gap(.sourceFailed), time: Clock.at(10))])
        #expect(grouper.bursts.isEmpty)
    }

    @Test func `a connection first seen before a gap already read has a burst of its own, sealed by the gap`() throws {
        let app = try #require(Self.app)
        let code = try #require(Self.code)
        var grouper = BurstGrouper()
        let before = try grouper.apply([
            Flow.ended(app, code, from: 0, to: 1),
            Marks.gap(10, 20, .subscriberFellBehind),
            Flow.ended(app, code, from: 21, to: 22),
        ])
        #expect(before.map(\.seal) == [Burst.Seal(reason: .gap(.subscriberFellBehind), time: Clock.at(10))])
        // Restated after the gap, as a resync can: first seen before the gap started, and at its start.
        let late = try grouper.apply([
            Flow.ended(app, code, from: 5, to: 6),
            Flow.ended(app, code, from: 10, to: 11),
        ])
        #expect(late.map(\.connections) == [1, 1])
        #expect(late.map(\.seal) == Array(
            repeating: Burst.Seal(reason: .gap(.subscriberFellBehind), time: Clock.at(10)),
            count: 2
        ))
        #expect(grouper.bursts.map(\.connections) == [1])
        #expect(grouper.bursts.first?.firstSighting.time == Clock.at(21))
    }

    @Test func `a connection first seen inside a gap is after its start, and joins what follows`() throws {
        let app = try #require(Self.app)
        let code = try #require(Self.code)
        let bursts = try BurstGrouper.group([
            Flow.ended(app, code, from: 0, to: 1),
            Marks.gap(10, 20, .subscriberFellBehind),
            Flow.ended(app, code, from: 15, to: 16),
            Flow.ended(app, code, from: 25, to: 26),
        ])
        #expect(bursts.map(\.connections) == [1, 2], "\(outline(bursts))")
    }

    @Test func `a burst is never called quiet across a gap, but quiet seen before one stands`() throws {
        let app = try #require(Self.app)
        let code = try #require(Self.code)
        let across = try BurstGrouper.group([
            Flow.ended(app, code, from: 0, to: 1),
            Marks.gap(30, 90),
            Marks.watermark(200),
        ])
        #expect(across.first?.seal == Burst.Seal(reason: .gap(.fellBehind), time: Clock.at(30)))
        let before = try BurstGrouper.group([
            Flow.ended(app, code, from: 0, to: 1),
            Marks.gap(70, 90),
            Marks.watermark(200),
        ])
        #expect(before.first?.seal == Burst.Seal(reason: .quiet, time: Clock.at(61)))
    }

    @Test func `a gap in the process stream seals nothing, since connections were observed through it`() throws {
        let app = try #require(Self.app)
        let code = try #require(Self.code)
        let bursts = try BurstGrouper.group([
            Flow.ended(app, code, from: 0, to: 1),
            Marks.gap(10, 20, .notRunning, stream: .processes),
            Flow.ended(app, code, from: 30, to: 31),
        ])
        #expect(bursts.map(\.connections) == [2])
        #expect(bursts.first?.seal == nil)
    }

    @Test func `a gap in the process stream does not move the connection stream's time on`() throws {
        let app = try #require(Self.app)
        let code = try #require(Self.code)
        var grouper = BurstGrouper()
        try grouper.apply([Flow.ended(app, code, from: 0, to: 1)])
        // The two streams have no order between them: the process stream's gap can come before connections of the
        // same stretch, and must not seal what they would have joined.
        try grouper.apply([Marks.gap(100, 110, .notRunning, stream: .processes)])
        try grouper.apply([Flow.ended(app, code, from: 50, to: 51)])
        #expect(grouper.bursts.map(\.connections) == [2])
    }
}
