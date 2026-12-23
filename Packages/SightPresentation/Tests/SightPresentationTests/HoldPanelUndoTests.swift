// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightPolicy
@testable import SightPresentation
import Testing

/// What the hold prompt's panel says where an answer did not count and what it changed could not be taken back whole
/// (`HoldPanel`, `docs/engineering/views.md` §12.12). It is never silent about that: an entry or a grant that the
/// person was told came too late may still apply.
struct HoldPanelUndoTests {
    /// An answer that lasts, and the notice that its change may still apply.
    struct Lasting: Sendable, CustomTestStringConvertible {
        let choice: HoldChoice
        let notice: HoldNotice

        var testDescription: String {
            "\(choice)"
        }
    }

    static let lasting = [
        Lasting(choice: .allowForSession, notice: .sessionNotUndone),
        Lasting(choice: .addToScope, notice: .scopeNotUndone),
    ]

    /// A panel with an answer out, and the answer.
    static func answered(_ choice: HoldChoice) throws -> (bench: PanelBench, answer: PromptAnswer) {
        var bench = try HoldPanelTests.ready()
        let answer = try HoldPanelAnswerTests.answer(choice, &bench)
        return (bench, answer)
    }

    /// The notice stands by itself for ten seconds, and then it has been said.
    static func checkStandsAlone(_ notice: HoldNotice, _ bench: inout PanelBench) {
        #expect(bench.panel.content == .notice(notice))
        #expect(bench.panel.nextMoment == bench.now.steady + 10 * PanelBench.second)
        bench.wait(microseconds: 10 * PanelBench.second - 1)
        #expect(bench.panel.advance(to: bench.now.steady) == nil)
        bench.wait(microseconds: 1)
        #expect(bench.panel.advance(to: bench.now.steady) == .close)
        #expect(bench.panel.content == nil)
        #expect(bench.panel.follow(bench.queue, at: bench.now.steady) == nil)
        #expect(bench.panel.content == nil)
    }

    // MARK: Too late

    /// Nothing is said of what was added or allowed being gone, whichever comes first, the end or the reply.
    @Test(arguments: lasting, [true, false])
    func `an answer that came too late and could not be undone says so, and not that nothing changed`(
        _ row: Lasting,
        endComesFirst: Bool
    ) throws {
        var (bench, answer) = try Self.answered(row.choice)
        bench.wait(seconds: 30)
        if endComesFirst {
            #expect(bench.endDue() == nil)
        }
        let reply = try bench.resolve(answer)
        #expect(reply.result == .notWaiting)
        #expect(bench.tell(answer, .replied(reply), mustSendAgain: true) == .redraw)
        Self.checkStandsAlone(row.notice, &bench)
    }

    /// The pause ended the hold and closed the panel, with the change still on its way back.
    @Test(arguments: lasting)
    func `the panel comes again for it where the hold had gone with nothing said`(_ row: Lasting) throws {
        var (bench, answer) = try Self.answered(row.choice)
        let ends = try bench.queue.pause(.agent(key: Held.agent), at: bench.now)
        #expect(bench.panel.follow(bench.queue, ends: ends, at: bench.now.steady) == .close)
        let reply = try bench.resolve(answer)
        #expect(reply.result == .notWaiting)
        #expect(bench.tell(answer, .replied(reply), mustSendAgain: true) == .show)
        Self.checkStandsAlone(row.notice, &bench)
    }

    // MARK: On a hold

    /// The hold waits on, since nobody could be told of the answer. That its change may still apply matters more than
    /// that it was not made.
    @Test(arguments: lasting)
    func `a hold that still waits says it in place of the refusal, and can be answered again`(_ row: Lasting) throws {
        var (bench, answer) = try Self.answered(row.choice)
        #expect(bench.tell(answer, .refused, mustSendAgain: true) == .redraw)
        #expect(bench.panel.refusal == row.notice)
        #expect(try bench.prompt == bench.queue.prompt)
        // Its answers wait their second again, and answering does not take the line away.
        bench.wait()
        let once = try #require(try bench.press(.allowOnce))
        #expect(bench.panel.refusal == row.notice)
        #expect(try bench.tell(once, .replied(bench.resolve(once))) == .redraw)
        Self.checkStandsAlone(row.notice, &bench)
    }

    /// The next hold does not wait behind it, and has the line instead. The line names the answer, which was not given
    /// to that hold.
    @Test(arguments: lasting)
    func `the next hold has the line, and it stands by itself once nothing waits`(_ row: Lasting) throws {
        var (bench, answer) = try Self.answered(row.choice)
        try bench.hold(to: "other.example")
        bench.wait(seconds: 30)
        let reply = try bench.resolve(answer)
        #expect(bench.tell(answer, .replied(reply), mustSendAgain: true) == .redraw)
        #expect(try bench.prompt.hold != answer.prompt.hold)
        #expect(bench.panel.refusal == row.notice)

        bench.wait()
        let kept = try #require(try bench.press(.keepStopped))
        // A Keep stopped changes no policy, so it undoes nothing.
        #expect(try bench.tell(kept, .replied(bench.resolve(kept))) == .redraw)
        Self.checkStandsAlone(row.notice, &bench)
    }

    /// The end of the first hold brought the next one before the word came that its change could not be undone.
    @Test(arguments: lasting)
    func `a hold that is on the panel already is drawn again with the line`(_ row: Lasting) throws {
        var (bench, answer) = try Self.answered(row.choice)
        try bench.hold(to: "other.example")
        bench.wait(seconds: 30)
        #expect(bench.endDue() == .redraw)
        #expect(bench.panel.refusal == nil)
        bench.wait()
        #expect(try bench.tell(answer, .replied(bench.resolve(answer)), mustSendAgain: true) == .redraw)
        #expect(bench.panel.refusal == row.notice)
        // The person has not read the line yet, so what allows waits; what stops does not.
        #expect(try bench.press(.allowOnce) == nil)
        var other = bench
        #expect(try other.press(.keepStopped) != nil)
        bench.wait()
        #expect(try bench.press(.allowOnce) != nil)
    }

    @Test func `a hold that comes while the notice stands has the line, and the notice stands again after it`() throws {
        var (bench, answer) = try Self.answered(.addToScope)
        bench.wait(seconds: 30)
        _ = try bench.tell(answer, .replied(bench.resolve(answer)), mustSendAgain: true)
        bench.wait(seconds: 9)
        let flow = try bench.hold(to: "other.example")
        #expect(flow.change == .redraw)
        #expect(bench.panel.refusal == .scopeNotUndone)
        #expect(bench.panel.nextMoment == nil)
        bench.wait(seconds: 30)
        #expect(bench.endDue() == .redraw)
        Self.checkStandsAlone(.scopeNotUndone, &bench)
    }

    // MARK: Once it is undone

    @Test func `the line goes from a hold once the change has been taken back`() throws {
        var (bench, answer) = try Self.answered(.addToScope)
        #expect(bench.panel.undone(at: bench.now.steady) == nil)
        #expect(bench.tell(answer, .refused, mustSendAgain: true) == .redraw)
        bench.wait()
        #expect(bench.panel.undone(at: bench.now.steady) == .redraw)
        // What is left to say is that the change was not made. What allows waits until that is read.
        #expect(bench.panel.refusal == .changeRefused)
        #expect(try bench.press(.allowOnce) == nil)
        var other = bench
        #expect(try other.press(.keepStopped) != nil)
        #expect(bench.panel.undone(at: bench.now.steady) == nil)
        bench.wait(seconds: 30)
        #expect(bench.endDue() == .close)
    }

    /// It is about to go by itself, and it would be gone before it was read.
    @Test func `a notice that stands is left to stand its time`() throws {
        var (bench, answer) = try Self.answered(.allowForSession)
        bench.wait(seconds: 30)
        _ = try bench.tell(answer, .replied(bench.resolve(answer)), mustSendAgain: true)
        #expect(bench.panel.undone(at: bench.now.steady) == nil)
        #expect(bench.panel.follow(bench.queue, at: bench.now.steady) == nil)
        #expect(bench.panel.content == .notice(.sessionNotUndone))
        // A hold that takes its place says nothing of it any more.
        try bench.hold(to: "other.example")
        #expect(bench.panel.refusal == nil)
        bench.wait(seconds: 30)
        #expect(bench.endDue() == .close)
    }

    /// A later answer that lasts is stored and sent as a whole policy, made from the one without the change.
    @Test(arguments: lasting)
    func `a later change that was stored and sent undoes it`(_ row: Lasting) throws {
        var (bench, answer) = try Self.answered(.addToScope)
        #expect(bench.tell(answer, .refused, mustSendAgain: true) == .redraw)
        bench.wait()
        let again = try HoldPanelAnswerTests.answer(row.choice, &bench)
        #expect(bench.panel.refusal == .scopeNotUndone)
        #expect(try bench.tell(again, .replied(bench.resolve(again))) == .close)
        #expect(bench.panel.content == nil)
    }

    /// It was refused before anything was stored or sent, so what could not be undone is as it was.
    @Test func `a later change that was refused undoes nothing`() throws {
        var (bench, answer) = try Self.answered(.addToScope)
        #expect(bench.tell(answer, .refused, mustSendAgain: true) == .redraw)
        bench.wait()
        let again = try #require(try bench.press(.allowForSession))
        #expect(bench.tell(again, .refused) == .redraw)
        #expect(bench.panel.refusal == .scopeNotUndone)
    }

    /// A pause ends the hold with the second answer out, so the notice about the first stands when the word comes that
    /// the second could not be undone either.
    @Test func `a second change that could not be undone is said in place of the first`() throws {
        var (bench, answer) = try Self.answered(.addToScope)
        #expect(bench.tell(answer, .refused, mustSendAgain: true) == .redraw)
        bench.wait()
        let again = try #require(try bench.press(.allowForSession))
        let ends = try bench.queue.pause(.agent(key: Held.agent), at: bench.now)
        #expect(bench.panel.follow(bench.queue, ends: ends, at: bench.now.steady) == .redraw)
        #expect(bench.panel.content == .notice(.scopeNotUndone))
        bench.wait(seconds: 5)
        #expect(try bench.tell(again, .replied(bench.resolve(again)), mustSendAgain: true) == .redraw)
        Self.checkStandsAlone(.sessionNotUndone, &bench)
    }
}
