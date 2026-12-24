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

    /// Whether the reason is known or not.
    @Test(arguments: Marks.reasons)
    func `a gap seals every open burst at its start, and what follows it opens new ones`(
        reason: Observed<GapReason>
    ) throws {
        let app = try #require(Self.app)
        let other = try #require(Self.other)
        let code = try #require(Self.code)
        let bursts = try BurstGrouper.group([
            Flow.ended(app, code, from: 0, to: 1),
            Flow.ended(other, code, from: 5, to: 6),
            Marks.gap(10, 20, because: reason),
            Flow.ended(app, code, from: 21, to: 22),
            Flow.ended(other, code, from: 23, to: 24),
        ])
        try #require(bursts.count == 4, "\(outline(bursts))")
        #expect(bursts.map(\.connections) == [1, 1, 1, 1])
        #expect(bursts[0].seal == Burst.Seal(reason: .gap(reason), time: Clock.at(10)))
        #expect(bursts[1].seal == Burst.Seal(reason: .gap(reason), time: Clock.at(10)))
        #expect(bursts[2].seal == nil)
    }

    /// Two gaps with the same two times, given in both orders: the burst says the reason that is known.
    @Test(arguments: UnknownReason.allCases)
    func `the order gaps come in says nothing, and a reason that is known comes first`(_ why: UnknownReason) throws {
        let app = try #require(Self.app)
        let code = try #require(Self.code)
        let gaps = try [Marks.gap(10, 20, because: .unknown(why)), Marks.gap(10, 20, .switchedOff)]
        for given in [gaps, gaps.reversed()] {
            let bursts = try BurstGrouper.group([Flow.ended(app, code, from: 0, to: 1)] + given)
            #expect(bursts.map(\.seal) == [
                Burst.Seal(reason: .gap(.known(.switchedOff)), time: Clock.at(10)),
            ])
        }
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
        #expect(closed.map(\.seal) == [Burst.Seal(reason: .gap(.known(.sourceFailed)), time: Clock.at(10))])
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
        #expect(before.map(\.seal) == [Burst.Seal(reason: .gap(.known(.subscriberFellBehind)), time: Clock.at(10))])
        // Restated after the gap, as a resync can: first seen before the gap started, and at its start.
        let late = try grouper.apply([
            Flow.ended(app, code, from: 5, to: 6),
            Flow.ended(app, code, from: 10, to: 11),
        ])
        #expect(late.map(\.connections) == [1, 1])
        #expect(late.map(\.seal) == Array(
            repeating: Burst.Seal(reason: .gap(.known(.subscriberFellBehind)), time: Clock.at(10)),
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

    /// No record says whether a connection's counts are the system's own total or were added up around a gap, so a line
    /// counts the connections a gap started in the life of, whichever burst they are in by the time they end.
    @Test func `a line knows how many of its connections were open as a gap started`() throws {
        let app = try #require(Self.app)
        let code = try #require(Self.code)
        let open = ConnectionID()
        let stopped = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(open, subject: app, destination: code, firstSeen: 0)),
            .connection(Flow.record(stopped, subject: app, destination: code, firstSeen: 1)),
            // Over before the gap, and as it started.
            Flow.ended(app, code, from: 2, to: 6),
            Flow.ended(app, code, from: 3, to: 10),
            Marks.gap(10, 20),
            // Inside the gap and after it.
            Flow.ended(app, code, from: 15, to: 16),
            Flow.ended(app, code, from: 25, to: 26),
            .connection(Flow.record(open, subject: app, destination: code, firstSeen: 0, end: 30)),
            .connection(Flow.record(
                stopped, subject: app, destination: code, firstSeen: 1, lastSeen: 40, end: 40, verdict: .stop
            )),
        ])
        #expect(bursts.map(\.connections) == [3, 2, 1], "\(outline(bursts))")
        #expect(bursts.map(\.acrossGap) == [1, 0, 1])
        // Told of only once it is over, after the gap.
        let late = try BurstGrouper.group([Flow.ended(app, code, from: 5, to: 40), Marks.gap(10, 20)])
        #expect(late.map(\.acrossGap) == [1])
        let ofProcesses = try BurstGrouper.group([
            Flow.ended(app, code, from: 5, to: 40),
            Marks.gap(10, 20, .notRunning, stream: .processes),
        ])
        #expect(ofProcesses.map(\.acrossGap) == [0])
    }

    @Test func `a burst is never called quiet across a gap, but quiet seen before one stands`() throws {
        let app = try #require(Self.app)
        let code = try #require(Self.code)
        let across = try BurstGrouper.group([
            Flow.ended(app, code, from: 0, to: 1),
            Marks.gap(30, 90),
            Marks.watermark(200),
        ])
        #expect(across.first?.seal == Burst.Seal(reason: .gap(.known(.fellBehind)), time: Clock.at(30)))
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
