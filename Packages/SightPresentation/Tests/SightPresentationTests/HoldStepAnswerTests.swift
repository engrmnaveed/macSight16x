// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightPolicy
@testable import SightPresentation
import Testing

/// What the step for the scope names is what an Add to scope adds, or nothing is (`HoldPanel.press`, `HoldAnswering`,
/// policy-engine §6). What an entry would be for depends on the knowledge base, which can change between the two.
@Suite(.hangCeiling)
struct HoldStepAnswerTests {
    // MARK: What is carried out

    /// A service was listed at the host after the step was drawn, or one was taken out.
    @Test(arguments: [true, false])
    func `an entry for something else than the step named is not added`(_ serviceIsNew: Bool) async throws {
        let (old, new) = try serviceIsNew
            ? (Held.compiler(), Held.compilerWithService()) : (Held.compilerWithService(), Held.compiler())
        let desk = try AnswerDesk(compiler: new)
        let named = try #require(desk.prompt.reach(of: .addToScope, with: old))
        let isNow = try #require(desk.prompt.reach(of: .addToScope, with: new))
        #expect(try (serviceIsNew ? isNow : named) == .service(ServiceKey("example-drop")))
        #expect(named != isNow)

        let result = try await desk.carryOut(.addToScope, adding: named)
        #expect(result.outcome == .mustReadAgain)
        #expect(!result.mustSendAgain)
        #expect(await desk.steps.isEmpty)
        #expect(result.policy == desk.before)
        #expect(await desk.queue.prompt?.hold == desk.prompt.hold)

        // Read again, it is added, and it is what was read.
        let again = try await desk.carryOut(.addToScope, adding: isNow)
        let made = again.policy.policy.scopes.filter { !desk.before.policy.scopes.contains($0) }.flatMap(\.mayReach)
        let service: ScopeEntry.Target = try .service(ServiceKey("example-drop"))
        let host: ScopeEntry.Target = try .host(DomainName(Held.host))
        #expect(made.count { $0.target == service } == (serviceIsNew ? 1 : 0))
        #expect(made.count { $0.target == host } == (serviceIsNew ? 0 : 1))
    }

    /// The other answer that lasts is for the one destination, whatever is known of it.
    @Test func `an Allow for this session is the same with any knowledge base`() async throws {
        for compiler in try [Held.compiler(), Held.compilerWithService()] {
            let desk = try AnswerDesk(compiler: compiler)
            guard case let .replied(reply) = try await desk.carryOut(.allowForSession).outcome else {
                Issue.record("no reply to an Allow for this session")
                return
            }
            #expect(reply.result == .taken)
        }
    }

    // MARK: On the panel

    /// The answer adds what the step named, so there is no such answer without it, and no other answer has one.
    @Test func `an Add to scope carries what its step named, and counts for nothing without it`() throws {
        var bench = try HoldPanelTests.ready()
        let hold = try bench.prompt.hold
        let named = try #require(try PanelBench.target(of: .addToScope, on: bench.prompt))
        #expect(bench.panel.press(.allowOnce, adding: named, on: hold, at: bench.now.steady) == nil)
        _ = try bench.setAddingToScope(true)
        bench.wait()
        #expect(bench.panel.press(.addToScope, on: hold, at: bench.now.steady) == nil)
        let answer = bench.panel.press(.addToScope, adding: named, on: hold, at: bench.now.steady)
        #expect(answer?.adding == named)
    }

    /// The step has other words now. They are read before they are answered, by the person who had answered the others.
    @Test func `a step that named something else stays open, to be read again`() throws {
        var bench = try HoldPanelTests.ready()
        let answer = try HoldPanelAnswerTests.answer(.addToScope, &bench)
        #expect(bench.tell(answer, .mustReadAgain) == .redraw)
        #expect(bench.panel.isAddingToScope)
        #expect(bench.panel.lines == [.stepChanged])
        #expect(try bench.prompt == bench.queue.prompt)
        bench.wait(microseconds: PanelBench.second - 1)
        #expect(try bench.press(.addToScope) == nil)
        bench.wait(microseconds: 1)

        var closed = bench
        #expect(try closed.setAddingToScope(false) == .redraw)
        #expect(closed.panel.lines.isEmpty)
        // The answer that follows carries what the step names then.
        let named = try AnswerTarget.service(ServiceKey("example-drop"))
        let again = try bench.panel.press(.addToScope, adding: named, on: bench.prompt.hold, at: bench.now.steady)
        #expect(again?.adding == named)
        #expect(bench.panel.lines.isEmpty)
    }

    /// Neither line stands in the other's place.
    @Test func `a step that has to be read again says so beside a change that still applies`() throws {
        var (bench, answer) = try HoldPanelUndoTests.answered(.allowForSession)
        #expect(bench.tell(answer, .refused, mustSendAgain: true) == .redraw)
        bench.wait()
        let again = try HoldPanelAnswerTests.answer(.addToScope, &bench)
        #expect(bench.tell(again, .mustReadAgain) == .redraw)
        #expect(bench.panel.lines == [.sessionNotUndone, .stepChanged])
    }

    /// The hold ended while the answer was on its way: nothing was added, and that is what is said.
    @Test func `an Add to scope for another thing, on a hold that has ended, came too late`() throws {
        var bench = try HoldPanelTests.ready()
        let answer = try HoldPanelAnswerTests.answer(.addToScope, &bench)
        bench.wait(seconds: 30)
        #expect(bench.endDue() == nil)
        #expect(bench.tell(answer, .mustReadAgain) == .redraw)
        #expect(bench.panel.content == .notice(.alreadyStoppedNotAdded))
    }
}
