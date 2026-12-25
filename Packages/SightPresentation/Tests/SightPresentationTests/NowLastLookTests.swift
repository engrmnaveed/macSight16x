// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import Testing

/// Which moment is the last look at the Now page (views.md §16.4), and that nothing but the page can learn it.
@Suite(.hangCeiling)
@MainActor
struct NowLastLookTests {
    static let now = AgentsDay.now

    static func seconds(_ seconds: Double) -> Date {
        now.addingTimeInterval(seconds)
    }

    // MARK: Which moment it is

    @Test func `there is none until the page was seen and went out of sight`() {
        let look = NowLastLook()
        #expect(look.moment == nil)
        look.showed(connectionsReadThrough: .known(Self.now), at: Self.now)
        #expect(look.moment == nil, "a person who looks still has not looked last")
        look.ended()
        #expect(look.moment == Self.now)
    }

    /// What came after the last read was never on the page. By the moment it went out of sight, 40 seconds later, that
    /// would not be told as new.
    @Test func `it is how far the connections were read in the last read shown, and not when the page went`() {
        let look = NowLastLook()
        look.showed(connectionsReadThrough: .known(Self.seconds(-3)), at: Self.now)
        look.showed(connectionsReadThrough: .known(Self.seconds(57)), at: Self.seconds(60))
        look.ended()
        #expect(look.moment == Self.seconds(57))
    }

    /// A day read too short a way was on the page no further than it was read. A source whose own clock runs ahead
    /// says nothing of a time to come, or what comes until then would not be told as new.
    @Test func `it is never later than the read itself`() {
        for (through, expected) in [(-900.0, -900.0), (0, 0), (30, 0)] {
            let look = NowLastLook()
            look.showed(connectionsReadThrough: .known(Self.seconds(through)), at: Self.now)
            look.ended()
            #expect(look.moment == Self.seconds(expected))
        }
    }

    /// The last read that was shown is the last look, also where the clock was set back since the one before. A look
    /// that never went back would leave nothing to be told as new until the clock had caught up with it.
    @Test func `it goes back with a clock that is set back`() {
        let look = NowLastLook()
        for second in [0.0, -3600, -3540] {
            look.showed(connectionsReadThrough: .known(Self.seconds(second)), at: Self.seconds(second))
            look.ended()
            #expect(look.moment == Self.seconds(second))
        }
    }

    /// The page can come into sight and go before a read of it is in, and in live mode there is none to come.
    @Test func `a stay in which no read was shown is no look`() {
        let look = NowLastLook()
        look.ended()
        #expect(look.moment == nil)
        look.showed(connectionsReadThrough: .known(Self.now), at: Self.now)
        look.ended()
        look.ended()
        #expect(look.moment == Self.now, "the one before stands")
    }

    /// The page then says that connections aren't visible, and no line stands there to have been seen.
    @Test func `a read that knows of no connections is no look, and takes none away`() {
        for reason in UnknownReason.allCases {
            let look = NowLastLook()
            look.showed(connectionsReadThrough: .unknown(reason), at: Self.now)
            look.ended()
            #expect(look.moment == nil)
            look.showed(connectionsReadThrough: .known(Self.now), at: Self.now)
            look.showed(connectionsReadThrough: .unknown(reason), at: Self.seconds(60))
            look.ended()
            #expect(look.moment == Self.now)
        }
    }

    /// The sample day stands at 10:02. A second showing of the page would otherwise have nothing newer for good.
    @Test func `demo mode's stays as it is`() {
        let look = NowLastLook(staysAt: AgentsDay.at(9, 43))
        #expect(look.moment == AgentsDay.at(9, 43))
        for _ in 0 ..< 2 {
            look.showed(connectionsReadThrough: .known(Self.now), at: Self.now)
            look.ended()
            #expect(look.moment == AgentsDay.at(9, 43))
        }
    }

    // MARK: Who can learn it

    @Test func `printing it shows none of it`() {
        let look = NowLastLook(staysAt: Self.now)
        look.showed(connectionsReadThrough: .known(Self.now), at: Self.now)
        var dumped = ""
        dump(look, to: &dumped)
        #expect("\(look)" == "<last look>" && String(reflecting: look) == "<last look>")
        #expect(dumped == "- <last look> #0\n", "the number is dump's own, of the first object it meets")
        #expect(Mirror(reflecting: look).children.isEmpty)
    }
}
