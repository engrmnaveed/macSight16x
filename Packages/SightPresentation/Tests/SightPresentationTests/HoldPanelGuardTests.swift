// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
import SightExplain
import SightPolicy
@testable import SightPresentation
import Testing

/// What a move and a covering of the hold prompt do to its answers (`HoldPanel`, `HoldSight`,
/// `docs/engineering/views.md` §12.12).
///
/// Another program may be able to cause either whenever it likes. So an answer that lets something through waits its
/// second again, and an answer that stops something never does: or that program could keep the person from ever
/// stopping it.
@Suite(.hangCeiling)
struct HoldPanelGuardTests {
    static let allowing: [HoldChoice] = [.allowOnce, .allowForSession]

    /// Everything that can happen to the window while a hold is on it, as macOS tells the app of it.
    enum Event: CaseIterable, Sendable {
        case moved, coveredAndUncovered, displaysChanged, sleptAndWoke, sessionSwitchedOutAndBack

        func happen(to window: inout WindowBench) {
            switch self {
            case .moved: window.move(byX: 40)
            case .coveredAndUncovered:
                window.isSeen(false)
                window.isSeen(true)
            case .displaysChanged: window.displaysChanged()
            case .sleptAndWoke:
                window.visibility(MeterVisibility(screensAreAwake: false))
                window.visibility(MeterVisibility())
            case .sessionSwitchedOutAndBack:
                window.visibility(MeterVisibility(sessionIsActive: false))
                window.visibility(MeterVisibility())
            }
        }
    }

    // MARK: Each case, to the microsecond

    @Test(arguments: Event.allCases)
    func `an answer that allows waits a second again, and what stops it counts at once`(_ event: Event) throws {
        var window = try WindowBench()
        event.happen(to: &window)
        try window.expectOnlyStopping()
        window.bench.wait(microseconds: PanelBench.second - 1)
        try window.expectOnlyStopping()
        window.bench.wait(microseconds: 1)
        try window.expectEveryAnswer()
    }

    @Test(arguments: Event.allCases)
    func `an Add to scope waits a second again, in the step that stays open`(_ event: Event) throws {
        var window = try WindowBench()
        _ = try window.bench.setAddingToScope(true)
        window.bench.wait(seconds: 2)
        event.happen(to: &window)
        #expect(window.bench.panel.isAddingToScope)
        #expect(window.bench.panel.heldBack == .movedInStep)
        window.bench.wait(microseconds: PanelBench.second - 1)
        #expect(try window.bench.press(.addToScope) == nil)
        window.bench.wait(microseconds: 1)
        #expect(try window.bench.press(.addToScope) != nil)
    }

    @Test func `moved: by its corner, however little at a time, and not by growing downward`() throws {
        var window = try WindowBench()
        // The details open: the bottom edge goes down and the answers stay.
        window.resize(toHeight: 700)
        try window.expectEveryAnswer()
        for _ in 0 ..< 3 {
            window.move(byX: 0.2)
        }
        try window.expectOnlyStopping()

        var other = try WindowBench()
        other.move(byY: 1)
        try other.expectOnlyStopping()
    }

    @Test func `covered by another window: nothing is allowed for as long, no countdown runs, and it can be stopped`()
        throws
    {
        var window = try WindowBench()
        window.isSeen(false)
        window.bench.wait(seconds: 10)
        try window.expectOnlyStopping()
        #expect(window.bench.queue.sight == .outOfSight)
        #expect(window.bench.endDue() == nil)
        // Uncovered again: the whole countdown from here, and a second for what allows.
        window.isSeen(true)
        #expect(try window.bench.prompt.deadline == window.bench.now.steady + 30 * PanelBench.second)
        try window.expectOnlyStopping()
        window.bench.wait()
        try window.expectEveryAnswer()
    }

    /// The limit of the guard. macOS says of a window only that some part of it can be seen, so the app hears nothing
    /// of another that covers a part of it, and no answer waits. Nothing may say that the prompt was whole.
    @Test func `covered in part: the app is told that it can be seen, as before, so nothing waits`() throws {
        var window = try WindowBench()
        window.isSeen(true)
        #expect(window.bench.queue.sight == .inSight)
        #expect(window.bench.panel.heldBack == nil)
        try window.expectEveryAnswer()
    }

    @Test func `the displays changed under it: an answer that allows waits even where the panel stays`() throws {
        var window = try WindowBench()
        let frame = window.frame
        window.displaysChanged()
        #expect(window.frame == frame)
        try window.expectOnlyStopping()
    }

    /// A hold that came while nothing could be seen is drawn first when it can be: that is its own first second, in
    /// which nothing counts, and it is said to have moved or been hidden only from then on.
    @Test func `the first time a hold can be seen is its first drawing`() throws {
        var window = try WindowBench(visibility: MeterVisibility(screensAreAwake: false))
        window.bench.wait(seconds: 5)
        window.visibility(MeterVisibility())
        #expect(window.bench.panel.heldBack == nil)
        window.bench.wait(microseconds: PanelBench.second - 1)
        for choice in HoldPanelTests.drawn {
            #expect(try window.bench.press(choice) == nil)
        }
        window.bench.wait(microseconds: 1)
        try window.expectEveryAnswer()
        Event.sleptAndWoke.happen(to: &window)
        try window.expectOnlyStopping()
        #expect(window.bench.panel.heldBack == .moved)
    }

    // MARK: Again and again

    /// What a program that wants neither to be stopped nor seen could do, for as long as a hold can wait: a minute,
    /// with the longest countdown there is. Every answer that stops is tried anew each time, at the first click after
    /// the disturbance and just before the next.
    @Test(arguments: [Event.moved, .coveredAndUncovered, .displaysChanged])
    func `for 50 ms in every 0.9 s of a minute, what stops it counts at the first click and nothing allows`(
        _ event: Event
    ) throws {
        let longest = try PolicySettings(
            noteFrom: 3, holdFrom: 6, holdTimeoutSeconds: 60, holdCapSeconds: 60, agentTimeout: .stop, appTimeout: .pass
        )
        var window = try WindowBench(settings: longest)
        let last = try window.bench.prompt.first.paused.steady + 60 * PanelBench.second
        var times = 0
        while window.bench.now.steady + 900_000 < last {
            times += 1
            switch event {
            case .coveredAndUncovered:
                window.isSeen(false)
                window.bench.wait(microseconds: 50000)
                window.isSeen(true)
            default:
                event.happen(to: &window)
                window.bench.wait(microseconds: 50000)
                event.happen(to: &window)
            }
            try window.expectOnlyStopping()
            window.bench.wait(microseconds: 849_999)
            try window.expectOnlyStopping()
            // The line stands the whole time, and does not blink.
            #expect(window.bench.panel.advance(to: window.bench.now.steady) == nil)
            #expect(window.bench.panel.heldBack == .moved)
            window.bench.wait(microseconds: 1)
        }
        #expect(times == 65)
    }

    // MARK: What is said

    @Test func `the line comes at once and goes two seconds after the last of it, by itself`() throws {
        var window = try WindowBench()
        #expect(window.bench.panel.heldBack == nil)
        window.move(byX: 40)
        #expect(window.change == .redraw)
        #expect(window.bench.panel.heldBack == .moved)
        #expect(window.bench.panel.lines.isEmpty)
        #expect(window.bench.panel.nextMoment == window.bench.now.steady + 2 * PanelBench.second)
        window.bench.wait(microseconds: 2 * PanelBench.second - 1)
        #expect(window.bench.panel.advance(to: window.bench.now.steady) == nil)
        window.bench.wait(microseconds: 1)
        #expect(window.bench.panel.advance(to: window.bench.now.steady) == .redraw)
        #expect(window.bench.panel.heldBack == nil)
        #expect(window.bench.panel.nextMoment == nil)
        try window.expectEveryAnswer()
    }

    /// One line has room. The one about the program's own doing lasts, so it is the one.
    @Test func `a prompt that keeps changing says that, and once it is calm that it moved`() throws {
        var window = try WindowBench()
        try window.bench.keepChanging(6, every: HoldPanelBusyTests.half)
        #expect(window.bench.panel.heldBack == .keepsChanging)
        window.bench.wait()
        window.move(byX: 40)
        #expect(window.bench.panel.heldBack == .keepsChanging)
        window.bench.wait()
        #expect(window.bench.panel.advance(to: window.bench.now.steady) == .redraw)
        #expect(window.bench.panel.heldBack == .moved)
        window.bench.wait()
        #expect(window.bench.panel.advance(to: window.bench.now.steady) == .redraw)
        #expect(window.bench.panel.heldBack == nil)
    }

    @Test func `nothing is said where nothing can be allowed, while an answer is out, or on the next hold`() throws {
        var window = try WindowBench()
        for flow in try window.bench.prompt.flows {
            window.bench.close(flow)
        }
        window.move(byX: 40)
        #expect(window.bench.panel.heldBack == .moved)
        let answer = try #require(try window.bench.press(.keepStopped))
        #expect(window.bench.panel.heldBack == nil)
        try window.bench.hold(to: "other.example")
        let reply = try window.bench.resolve(answer)
        #expect(window.bench.tell(answer, .replied(reply)) == .redraw)
        #expect(window.bench.panel.heldBack == nil)

        var other = try WindowBench(.notKnown)
        for flow in try other.bench.prompt.flows {
            other.bench.close(flow)
        }
        #expect(try other.bench.prompt.choices == [.keepStopped])
        other.move(byX: 40)
        #expect(other.bench.panel.heldBack == nil)
    }

    @Test func `with no hold on it a panel that moves says nothing`() throws {
        var window = try WindowBench()
        window.bench.wait(seconds: 30)
        #expect(window.bench.endDue() == .close)
        window.move(byX: 40)
        #expect(window.change == nil)
        #expect(window.bench.panel.heldBack == nil)
        #expect(window.bench.panel.nextMoment == nil)
    }
}

/// A panel with one hold that has stood for its second, in a window that tells what macOS would tell the app of it.
struct WindowBench {
    var bench: PanelBench
    private(set) var frame = CGRect(x: 600, y: 300, width: 440, height: 500)
    private var sight: HoldSight

    /// What the panel said the window is to do, the last time it moved.
    private(set) var change: HoldPanel.Change?

    init(
        _ actor: FlowActor? = nil,
        settings: PolicySettings = .standard,
        visibility: MeterVisibility = MeterVisibility()
    ) throws {
        sight = HoldSight(visibility)
        bench = PanelBench(settings: settings, sight: sight.prompt)
        try bench.hold(actor)
        sight.opened(at: frame)
        bench.wait()
    }

    mutating func move(byX across: CGFloat = 0, byY upward: CGFloat = 0) {
        frame = frame.offsetBy(dx: across, dy: upward)
        change = sight.stands(at: frame) ? bench.panel.moved(at: bench.now.steady) : nil
    }

    /// Another height, with the top edge where it was.
    mutating func resize(toHeight height: CGFloat) {
        frame = GlancePlacement.resized(frame, toHeight: height)
        move()
    }

    mutating func displaysChanged() {
        change = bench.panel.moved(at: bench.now.steady)
    }

    mutating func isSeen(_ isSeen: Bool) {
        sight.isSeen(isSeen)
        tell()
    }

    mutating func visibility(_ visibility: MeterVisibility) {
        sight.visibility = visibility
        tell()
    }

    private mutating func tell() {
        guard sight.prompt != bench.queue.sight else { return }
        bench.setSight(sight.prompt)
    }

    /// Keep stopped and the pause count now, each on a panel nobody else has clicked, and nothing that allows does.
    func expectOnlyStopping(sourceLocation: SourceLocation = #_sourceLocation) throws {
        let hold = try bench.prompt.hold
        var stopped = bench
        #expect(try stopped.press(.keepStopped) != nil, "Keep stopped", sourceLocation: sourceLocation)
        #expect(bench.panel.pressPause(on: hold, at: bench.now.steady) != nil, "Pause", sourceLocation: sourceLocation)
        for choice in HoldPanelGuardTests.allowing {
            var other = bench
            #expect(try other.press(choice) == nil, "\(choice)", sourceLocation: sourceLocation)
        }
    }

    /// Every answer counts now.
    func expectEveryAnswer(sourceLocation: SourceLocation = #_sourceLocation) throws {
        for choice in HoldPanelTests.drawn {
            var other = bench
            #expect(try other.press(choice) != nil, "\(choice)", sourceLocation: sourceLocation)
        }
    }
}
