// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightPolicy
@testable import SightPresentation
import Testing

/// The second click of a double click on the hold prompt (`HoldPanel`, `docs/engineering/views.md` §12.12). Each press
/// that counts puts something else under the pointer: the next hold, the step for the scope, or the answers again. What
/// comes there waits a second whatever it does, an answer that stops something too, so that nothing is answered unread.
@Suite(.hangCeiling)
struct HoldPanelDoubleClickTests {
    /// Presses each control that can come under the pointer, now and at the last moment before its second is over, then
    /// once it is.
    private func expectSecond(_ bench: PanelBench, _ comment: Comment) throws {
        let hold = try bench.prompt.hold
        for wait in [0, PanelBench.second / 4, PanelBench.second - 1] {
            var early = bench
            early.wait(microseconds: wait)
            for choice in HoldPanelTests.drawn {
                #expect(try early.press(choice) == nil, "\(comment): \(choice)")
            }
            #expect(early.panel.pressPause(on: hold, at: early.now.steady) == nil, "\(comment): pause")
        }
        for choice in HoldPanelTests.drawn {
            var late = bench
            late.wait()
            #expect(try late.press(choice)?.prompt.hold == hold, "\(comment): \(choice)")
        }
    }

    /// The hold that waited behind comes at once, with its Keep stopped where the last one's was.
    @Test(arguments: HoldChoice.allCases)
    func `a double click on an answer does not answer the next hold`(_ choice: HoldChoice) throws {
        var bench = try HoldPanelTests.ready()
        try bench.hold(to: "other.example")
        let first = try bench.prompt.hold
        let answer = try HoldPanelAnswerTests.answer(choice, &bench)
        let reply = try bench.resolve(answer)
        #expect(reply.result == .taken)
        #expect(bench.tell(answer, .replied(reply)) == .redraw)
        #expect(try bench.prompt.hold != first)
        try expectSecond(bench, "after \(choice)")
    }

    /// Back is where the first answer comes to stand.
    @Test func `a double click on Back does not press an answer`() throws {
        var bench = try HoldPanelTests.ready()
        #expect(try bench.setAddingToScope(true) == .redraw)
        bench.wait(seconds: 5)
        #expect(try bench.setAddingToScope(false) == .redraw)
        try expectSecond(bench, "after Back")
    }

    /// Nor does one on the link that opens the step add anything, or pause.
    @Test func `a double click on Add to scope in the footer adds nothing`() throws {
        var bench = try HoldPanelTests.ready()
        #expect(try bench.setAddingToScope(true) == .redraw)
        let hold = try bench.prompt.hold
        bench.wait(microseconds: PanelBench.second - 1)
        #expect(try bench.press(.addToScope) == nil)
        #expect(bench.panel.pressPause(on: hold, at: bench.now.steady) == nil)
        bench.wait(microseconds: 1)
        #expect(try bench.press(.addToScope)?.choice == .addToScope)
    }
}
