// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightPolicy
@testable import SightPresentation
import Testing

/// Which clicks on the hold prompt count (`HoldPanel`, `docs/engineering/views.md` §12.12).
struct HoldPanelTests {
    /// The answers the panel draws first, and those that allow.
    static let drawn: [HoldChoice] = [.keepStopped, .allowOnce, .allowForSession]

    /// A panel with one hold that has stood for its second.
    static func ready(_ actor: FlowActor? = nil) throws -> PanelBench {
        var bench = PanelBench()
        try bench.hold(actor)
        bench.wait()
        return bench
    }

    // MARK: What is shown

    @Test func `it comes with the first hold, is drawn again when that changes, and goes with the last`() throws {
        var bench = PanelBench()
        #expect(bench.panel.content == nil)
        #expect(bench.panel.follow(bench.queue, at: bench.now.steady) == nil)

        #expect(try bench.hold().change == .show)
        #expect(try bench.prompt == bench.queue.prompt)
        #expect(bench.panel.follow(bench.queue, at: bench.now.steady) == nil)
        #expect(try bench.hold(port: 8443).change == .redraw)
        #expect(try bench.prompt.ports == [443, 8443])

        // Another destination waits behind it, and nothing of it is shown.
        #expect(try bench.hold(to: "other.example").change == nil)
        let first = try bench.prompt.hold

        // Nobody answers: the next one comes at once, then nothing is left.
        bench.wait(seconds: 30)
        #expect(bench.endDue() == .redraw)
        #expect(try bench.prompt.hold != first)
        #expect(try bench.prompt == bench.queue.prompt)
        bench.wait(seconds: 30)
        #expect(bench.endDue() == .close)
        #expect(bench.panel.content == nil)
        #expect(bench.panel.nextMoment == nil)
    }

    // MARK: The second a click waits

    @Test(arguments: drawn)
    func `a click counts from one second after the hold was drawn`(_ choice: HoldChoice) throws {
        var bench = PanelBench()
        try bench.hold()
        #expect(try bench.press(choice) == nil)
        bench.wait(microseconds: PanelBench.second - 1)
        #expect(try bench.press(choice) == nil)
        bench.wait(microseconds: 1)
        let prompt = try bench.prompt
        #expect(try bench.press(choice) == PromptAnswer(prompt: prompt, choice: choice))
    }

    @Test func `the pause waits its second too, and names whom it covers`() throws {
        var bench = PanelBench()
        try bench.hold()
        let hold = try bench.prompt.hold
        #expect(bench.panel.pressPause(on: hold, at: bench.now.steady) == nil)
        bench.wait()
        #expect(try bench.panel.pressPause(on: hold, at: bench.now.steady) == .agent(key: Held.agent))

        var unsigned = try Self.ready(.app(signature: nil))
        let other = try unsigned.prompt.hold
        #expect(unsigned.panel.pressPause(on: other, at: unsigned.now.steady) == nil)
        #expect(try unsigned.press(.keepStopped) != nil)
    }

    /// What moves everything under the pointer: every control waits again.
    enum Disturbance: CaseIterable, Sendable {
        case panelMoved, sightLostAndBack, stepOpenedAndClosed

        func happen(to bench: inout PanelBench) throws {
            switch self {
            case .panelMoved:
                bench.panel.moved(at: bench.now.steady)
            case .sightLostAndBack:
                #expect(bench.setSight(.outOfSight) == .redraw)
                #expect(bench.setSight(.inSight) == .redraw)
            case .stepOpenedAndClosed:
                #expect(try bench.setAddingToScope(true) == .redraw)
                #expect(try bench.setAddingToScope(false) == .redraw)
            }
        }
    }

    @Test(arguments: Disturbance.allCases, drawn)
    func `every click waits again once what is under the pointer moved`(
        _ disturbance: Disturbance,
        _ choice: HoldChoice
    ) throws {
        var bench = try Self.ready()
        try disturbance.happen(to: &bench)
        let hold = try bench.prompt.hold
        #expect(try bench.press(choice) == nil)
        #expect(bench.panel.pressPause(on: hold, at: bench.now.steady) == nil)
        bench.wait(microseconds: PanelBench.second - 1)
        #expect(try bench.press(choice) == nil)
        bench.wait(microseconds: 1)
        #expect(try bench.press(choice) != nil)
    }

    /// How a hold can come to let go more than was read.
    enum Growth: CaseIterable, Sendable {
        case anotherFlow, anotherPort, largerAmount, amountNotKnown, anotherSession, backAfterAllClosed

        func happen(to bench: inout PanelBench) throws {
            switch self {
            case .anotherFlow: try bench.hold(amount: .midFlow(alreadySent: 0, attempted: .known(5)))
            case .anotherPort: try bench.hold(port: 22, amount: .midFlow(alreadySent: 0, attempted: .known(5)))
            case .largerAmount: try bench.hold(amount: .midFlow(alreadySent: 0, attempted: .known(9000)))
            case .amountNotKnown: try bench.hold()
            case .anotherSession: try bench.hold(Held.session(5151))
            case .backAfterAllClosed:
                for flow in try bench.prompt.flows {
                    bench.close(flow)
                }
                try bench.hold()
            }
        }
    }

    /// The person can always stop it at once: a program that keeps adding flows only delays being allowed.
    @Test(arguments: Growth.allCases)
    func `an answer that allows waits again when the hold grows, and Keep stopped does not`(_ growth: Growth) throws {
        var bench = PanelBench()
        try bench.hold(amount: .midFlow(alreadySent: 0, attempted: .known(5)))
        bench.wait()
        try growth.happen(to: &bench)
        #expect(try bench.press(.allowOnce) == nil)
        #expect(try bench.press(.allowForSession) == nil)
        var other = bench
        #expect(try other.press(.keepStopped) != nil)
        bench.wait(microseconds: PanelBench.second - 1)
        #expect(try bench.press(.allowOnce) == nil)
        bench.wait(microseconds: 1)
        let prompt = try bench.prompt
        #expect(try bench.press(.allowOnce)?.prompt.flows == prompt.flows)
        #expect(prompt == bench.queue.prompt)
    }

    /// The last flow closing takes Allow once away, and what comes after it moves up under the pointer.
    @Test func `an answer that allows waits again when one goes from beside it`() throws {
        var bench = try Self.ready()
        let flows = try bench.prompt.flows
        for flow in flows {
            #expect(bench.close(flow) == .redraw)
        }
        #expect(try bench.prompt.choices == [.keepStopped, .allowForSession, .addToScope])
        #expect(try bench.press(.allowForSession) == nil)
        bench.wait()
        #expect(try bench.press(.allowOnce) == nil)
        #expect(try bench.press(.allowForSession) != nil)
    }

    /// One flow of several closing lets go less, and moves nothing.
    @Test func `an answer that allows does not wait again when the hold shrinks`() throws {
        var bench = PanelBench()
        let flow = try bench.hold().flow
        try bench.hold()
        bench.wait()
        #expect(bench.close(flow) == .redraw)
        #expect(try bench.press(.allowOnce)?.prompt.flowsWaiting == 1)
    }

    // MARK: Out of sight

    @Test func `nothing is allowed on a prompt that cannot be seen, and it can still be kept stopped`() throws {
        var bench = try Self.ready()
        bench.setSight(.outOfSight)
        bench.wait(seconds: 5)
        #expect(try bench.press(.allowOnce) == nil)
        #expect(try bench.press(.allowForSession) == nil)
        #expect(try bench.setAddingToScope(true) == .redraw)
        bench.wait()
        #expect(try bench.press(.addToScope) == nil)
        _ = try bench.setAddingToScope(false)
        bench.wait()
        #expect(try bench.press(.keepStopped) != nil)
    }

    // MARK: The step for the scope

    @Test func `the step stands in place of the answers, and only its own button answers`() throws {
        var bench = try Self.ready()
        #expect(try bench.press(.addToScope) == nil)
        #expect(try bench.setAddingToScope(true) == .redraw)
        #expect(bench.panel.isAddingToScope)
        #expect(try bench.setAddingToScope(true) == nil)
        // The second click of a double click.
        #expect(try bench.press(.addToScope) == nil)
        bench.wait()
        for choice in Self.drawn {
            #expect(try bench.press(choice) == nil)
        }
        #expect(try bench.press(.addToScope)?.choice == .addToScope)
    }

    @Test func `a hold that offers no entry has no step, and the next hold does not begin in one`() throws {
        var bench = PanelBench()
        try bench.hold(.app(signature: nil))
        #expect(try bench.setAddingToScope(true) == nil)
        #expect(!bench.panel.isAddingToScope)

        try bench.hold(to: "next.example")
        bench.wait(seconds: 30)
        _ = bench.endDue()
        #expect(try bench.setAddingToScope(true) == .redraw)
        try bench.hold(to: "last.example")
        bench.wait(seconds: 30)
        _ = bench.endDue()
        #expect(!bench.panel.isAddingToScope)
    }

    // MARK: Which hold a click is for

    /// The hold a control was drawn for ends just before the click, and another stands in its place.
    @Test func `a click drawn for a hold that has gone answers nothing, and the next one waits its second`() throws {
        var bench = PanelBench()
        try bench.hold()
        let first = try bench.prompt.hold
        try bench.hold(to: "other.example")
        bench.wait(seconds: 30)
        #expect(bench.endDue() == .redraw)
        let second = try bench.prompt.hold
        for choice in Self.drawn {
            #expect(bench.panel.press(choice, on: first, at: bench.now.steady) == nil)
            #expect(bench.panel.press(choice, on: second, at: bench.now.steady) == nil)
        }
        bench.wait()
        for choice in Self.drawn {
            #expect(bench.panel.press(choice, on: first, at: bench.now.steady) == nil)
        }
        #expect(bench.panel.setAddingToScope(true, on: first, at: bench.now.steady) == nil)
        #expect(bench.panel.pressPause(on: first, at: bench.now.steady) == nil)
        #expect(bench.panel.press(.allowOnce, on: second, at: bench.now.steady)?.prompt.hold == second)
    }

    @Test func `a closed panel answers nothing`() throws {
        var bench = try Self.ready()
        let hold = try bench.prompt.hold
        bench.wait(seconds: 30)
        #expect(bench.endDue() == .close)
        #expect(bench.panel.press(.allowOnce, on: hold, at: bench.now.steady) == nil)
        bench.panel.moved(at: bench.now.steady)
        #expect(bench.panel.content == nil)
    }

    /// The filter ends the hold; until its word comes the panel stands, and nothing on it answers.
    @Test func `at its deadline the answers stop taking clicks, and the pause does not`() throws {
        var bench = try Self.ready()
        let hold = try bench.prompt.hold
        let left = try bench.prompt.deadline - bench.now.steady
        bench.wait(microseconds: left - 1)
        var inTime = bench
        #expect(try inTime.press(.allowOnce) != nil)
        bench.wait(microseconds: 1)
        for choice in Self.drawn {
            #expect(try bench.press(choice) == nil)
        }
        #expect(bench.panel.pressPause(on: hold, at: bench.now.steady) != nil)
    }
}
