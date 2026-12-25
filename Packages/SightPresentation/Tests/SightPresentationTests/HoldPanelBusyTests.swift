// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightPolicy
@testable import SightPresentation
import Testing

/// A program that is held and keeps changing its prompt (`HoldPanel`, `docs/engineering/views.md` §12.12). It can keep
/// itself from being allowed and never from being stopped, and the person is told why their click does nothing.
@Suite(.hangCeiling)
struct HoldPanelBusyTests {
    static let half = PanelBench.second / 2
    static let allowing: [HoldChoice] = [.allowOnce, .allowForSession]

    /// A panel whose prompt has changed every half second since it was drawn, `times` times.
    static func busy(_ times: Int = 6, every microseconds: Int64 = half) throws -> PanelBench {
        var bench = PanelBench()
        try bench.hold()
        try bench.keepChanging(times, every: microseconds)
        return bench
    }

    /// The whole time the hold waits: no answer that allows counts at any moment, and Keep stopped and the pause do at
    /// every one from the first second on.
    @Test func `twice a second, only what stops it counts, and a line says so from the third second on`() throws {
        var bench = PanelBench()
        try bench.hold()
        let hold = try bench.prompt.hold
        let quarter = Self.half / 2
        for time in 1 ... 100 {
            bench.wait(microseconds: quarter)
            _ = bench.panel.advance(to: bench.now.steady)
            if time.isMultiple(of: 2) {
                if try bench.prompt.flowsWaiting == 1 {
                    try bench.hold()
                } else {
                    try bench.close(#require(bench.prompt.flows.last))
                }
            }
            for choice in Self.allowing {
                #expect(try bench.press(choice) == nil, "\(choice) after \(time) quarters of a second")
            }
            var other = bench
            #expect(try (other.press(.keepStopped) != nil) == (time >= 4))
            #expect((bench.panel.pressPause(on: hold, at: bench.now.steady) != nil) == (time >= 4))
            #expect(bench.panel.heldBack == (time >= 12 ? .keepsChanging : nil))
        }
    }

    /// The line is for the person's click, so it stands where a click finds the answers waiting most of the time, and
    /// not where it has a second to count in.
    @Test(arguments: [(1_100_000, true), (1_999_999, true), (2_000_000, false)] as [(Int64, Bool)])
    func `the line stands while there is less than a second to click in`(_ every: Int64, _ isSaid: Bool) throws {
        var bench = try Self.busy(8, every: every)
        #expect(bench.panel.heldBack == (isSaid ? .keepsChanging : nil))
        // It does not say that no answer counts: once nothing changed for a second, one does.
        bench.wait()
        #expect(try bench.press(.allowOnce) != nil)
        #expect(bench.panel.heldBack == nil)
    }

    @Test func `a few connections that come together are no reason for the line`() throws {
        var bench = PanelBench()
        try bench.hold()
        for _ in 0 ..< 20 {
            try bench.hold()
        }
        #expect(bench.panel.heldBack == nil)
        bench.wait(seconds: 5)
        try bench.hold()
        #expect(bench.panel.heldBack == nil)
        #expect(bench.panel.nextMoment == nil)
    }

    @Test func `the line goes by itself two seconds after the last change, and no answer waits for that`() throws {
        var bench = try Self.busy()
        #expect(bench.panel.heldBack == .keepsChanging)
        #expect(bench.panel.nextMoment == bench.now.steady + 2 * PanelBench.second)
        bench.wait(microseconds: 2 * PanelBench.second - 1)
        #expect(bench.panel.advance(to: bench.now.steady) == nil)
        #expect(bench.panel.heldBack == .keepsChanging)
        bench.wait(microseconds: 1)
        #expect(bench.panel.advance(to: bench.now.steady) == .redraw)
        #expect(bench.panel.heldBack == nil)
        #expect(bench.panel.nextMoment == nil)
        #expect(try bench.press(.allowOnce) != nil)
    }

    /// A change that comes after a calm begins anew, also where no timer told of the calm.
    @Test func `changes that begin again are counted from their own first`() throws {
        var bench = try Self.busy()
        bench.wait(seconds: 10)
        try bench.hold()
        #expect(bench.panel.heldBack == nil)
        try bench.keepChanging(5, every: Self.half)
        #expect(bench.panel.heldBack == nil)
        try bench.keepChanging(1, every: Self.half)
        #expect(bench.panel.heldBack == .keepsChanging)
    }

    // MARK: Where it stands

    @Test func `in the step for the scope the line speaks of adding, and of going back`() throws {
        var bench = try Self.busy()
        #expect(try bench.setAddingToScope(true) == .redraw)
        #expect(bench.panel.heldBack == .keepsChangingInStep)
        try bench.keepChanging(6, every: Self.half)
        #expect(try bench.press(.addToScope) == nil)
        // Back is no answer and waits for nothing. Keep stopped is there again a second later, whatever changes.
        #expect(try bench.setAddingToScope(false) == .redraw)
        #expect(bench.panel.heldBack == .keepsChanging)
        try bench.keepChanging(2, every: Self.half)
        #expect(try bench.press(.keepStopped) != nil)
    }

    /// What the person or this Mac does moves things under the pointer, and is no sign of a busy program.
    @Test func `a panel that moves, goes out of sight or opens its step is not said to keep changing`() throws {
        var bench = try HoldPanelTests.ready()
        for _ in 0 ..< 10 {
            for disturbance in HoldPanelTests.Disturbance.allCases {
                bench.wait(microseconds: Self.half)
                try disturbance.happen(to: &bench)
            }
        }
        #expect(bench.panel.heldBack == .moved)
        bench.wait(seconds: 2)
        #expect(bench.panel.advance(to: bench.now.steady) == .redraw)
        #expect(bench.panel.heldBack == nil)
    }

    @Test func `nothing is said while an answer is out, or where there is nothing to allow`() throws {
        var bench = try Self.busy()
        let answer = try #require(try bench.press(.keepStopped))
        #expect(bench.panel.heldBack == nil)
        #expect(bench.tell(answer, .refused) == .redraw)
        #expect(bench.panel.lines == [.changeRefused])
        #expect(bench.panel.heldBack == .keepsChanging)

        // Flows of nobody Sight knows have no lasting answer, and once they close there is nothing to allow once.
        var other = PanelBench()
        try other.hold(.notKnown)
        #expect(try other.prompt.choices == [.keepStopped, .allowOnce])
        for _ in 0 ..< 6 {
            other.wait(microseconds: Self.half)
            try other.hold(.notKnown)
        }
        #expect(other.panel.heldBack == .keepsChanging)
        for flow in try other.prompt.flows {
            other.close(flow)
        }
        #expect(try other.prompt.choices == [.keepStopped])
        #expect(other.panel.heldBack == nil)
    }

    /// The next hold is another program's, or another place.
    @Test func `the next hold begins with nothing said`() throws {
        var bench = try Self.busy()
        try bench.hold(to: "other.example")
        bench.wait(seconds: 30)
        #expect(bench.endDue() == .redraw)
        #expect(bench.panel.heldBack == nil)
        #expect(bench.panel.nextMoment == nil)
    }
}
