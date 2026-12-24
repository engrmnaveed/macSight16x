// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The recent far ends of browsers: in memory only, for ten minutes after a connection's end (`../decisions.md` #98).
struct BrowserTailTests {
    private static func moment(_ elapsed: Double, store: Double? = nil) -> FlowMoment {
        FlowMoment(elapsed: .seconds(elapsed), store: Fixture.time(store ?? elapsed))
    }

    private static func facts(_ number: Int, end: Double? = nil) throws -> FlowFacts {
        let record = MadeFlow(number, MadeProcess.browser(10)).record(end: end)
        return try FlowFacts(record, sighted: record.sighted) { $0.addingTimeInterval(CoreBench.offset) }
    }

    @Test func `an open connection is held for as long as it is open`() throws {
        var tail = BrowserTail(endedLimit: 10)
        try tail.note(Self.facts(1), at: Self.moment(0))
        #expect(tail.nextExpiry == nil)
        tail.expire(at: .seconds(1_000_000))
        #expect(tail.farEnd(of: MadeFlow(1, nil).id)?.remote == FlowFact(MadeFlow(1, nil).remote))
        #expect(tail.farEnd(of: MadeFlow(1, nil).id)?.ended == nil)
    }

    /// One moment before the ten minutes and at them, counted from the end and not from when it was heard of.
    @Test func `an ended one is held for ten minutes after its end`() throws {
        var tail = BrowserTail(endedLimit: 10)
        try tail.note(Self.facts(1), at: Self.moment(0))
        try tail.note(Self.facts(1, end: 20), at: Self.moment(25))
        #expect(tail.nextExpiry == .seconds(620))
        tail.expire(at: .seconds(619.999))
        #expect(tail.farEnd(of: MadeFlow(1, nil).id)?.ended == Fixture.time(20))
        tail.expire(at: .seconds(620))
        #expect(tail.farEnd(of: MadeFlow(1, nil).id) == nil)
        #expect(tail.nextExpiry == nil)
    }

    @Test func `one that ended more than ten minutes ago is not held at all`() throws {
        var tail = BrowserTail(endedLimit: 10)
        try tail.note(Self.facts(1, end: 20), at: Self.moment(620))
        #expect(tail.endedCount == 0)
    }

    /// Were the time ever another one, an end already in the past would use up its part of that time, whatever it is.
    @Test(arguments: [300, 600, 1200])
    func `the time is written in one place`(seconds: Double) throws {
        var tail = BrowserTail(endedLimit: 10, span: .seconds(seconds))
        try tail.note(Self.facts(1, end: 0), at: Self.moment(seconds - 1))
        #expect(tail.nextExpiry == .seconds(seconds))
        try tail.note(Self.facts(2, end: 0), at: Self.moment(seconds))
        #expect(tail.endedCount == 1)
        tail.clear()
        try tail.note(Self.facts(3, end: 0), at: Self.moment(0))
        #expect(tail.nextExpiry == .seconds(seconds))
        #expect(BrowserTail.span == .seconds(600))
    }

    /// The store's clock was set back: the end reads as in the future, and gets ten minutes from now and no more.
    @Test func `a clock set back never holds one longer`() throws {
        var tail = BrowserTail(endedLimit: 10)
        try tail.note(Self.facts(1, end: 5000), at: Self.moment(100, store: 0))
        #expect(tail.nextExpiry == .seconds(700))
    }

    @Test func `over the limit the one that ended first goes first`() throws {
        var tail = BrowserTail(endedLimit: 2)
        for number in 1 ... 3 {
            try tail.note(Self.facts(number, end: Double(number)), at: Self.moment(10))
        }
        #expect(tail.endedCount == 2)
        #expect(tail.farEnd(of: MadeFlow(1, nil).id) == nil)
        #expect(tail.farEnd(of: MadeFlow(3, nil).id) != nil)
    }

    @Test func `one that ended inside a gap keeps where it went and not its counts`() throws {
        var tail = BrowserTail(endedLimit: 2)
        try tail.note(Self.facts(1), at: Self.moment(0))
        tail.end(MadeFlow(1, nil).id, at: Fixture.time(30), now: Self.moment(30))
        let farEnd = try #require(tail.farEnd(of: MadeFlow(1, nil).id))
        #expect(farEnd.ended == Fixture.time(30))
        #expect(farEnd.bytes == .unknown(.notReported))
        #expect(tail.openCount == 0)
        // One it does not hold is not made up.
        tail.end(MadeFlow(2, nil).id, at: Fixture.time(30), now: Self.moment(30))
        #expect(tail.farEnd(of: MadeFlow(2, nil).id) == nil)
    }

    @Test func `clearing forgets all of it, and none of it is ever printed`() throws {
        var tail = BrowserTail(endedLimit: 10)
        try tail.note(Self.facts(1), at: Self.moment(0))
        try tail.note(Self.facts(2, end: 1), at: Self.moment(1))
        let farEnd = try #require(tail.farEnd(of: MadeFlow(1, nil).id))
        #expect(String(describing: farEnd) == RecentFarEnd.placeholder)
        #expect(String(reflecting: farEnd) == RecentFarEnd.placeholder)
        tail.clear()
        #expect(tail.openCount == 0)
        #expect(tail.endedCount == 0)
        #expect(tail.nextExpiry == nil)
    }
}
