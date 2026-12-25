// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightPolicy
@testable import SightPresentation
import Testing

/// What the hold prompt's panel does once an answer was given: one that is taken, one that came too late and one that
/// could not be carried out (`HoldPanel`, `docs/engineering/views.md` §12.12).
@Suite(.hangCeiling)
struct HoldPanelAnswerTests {
    static func answer(_ choice: HoldChoice, _ bench: inout PanelBench) throws -> PromptAnswer {
        if choice == .addToScope {
            _ = try bench.setAddingToScope(true)
            bench.wait()
        }
        return try #require(try bench.press(choice), "\(choice) did not count")
    }

    @Test(arguments: HoldChoice.allCases)
    func `an answer that is taken closes the panel with nothing said`(_ choice: HoldChoice) throws {
        var bench = try HoldPanelTests.ready()
        let answer = try Self.answer(choice, &bench)
        let reply = try bench.resolve(answer)
        #expect(reply.result == .taken)
        #expect(bench.tell(answer, .replied(reply)) == .close)
        #expect(bench.panel.content == nil)
    }

    /// A flow that joined between the drawing and the click stays held, and is asked about anew.
    @Test func `an Allow once lets go what was drawn, and what came since is a new hold with a second of its own`()
        throws
    {
        var bench = try HoldPanelTests.ready()
        let drawn = try bench.prompt.flows
        let answer = try Self.answer(.allowOnce, &bench)
        let late = try bench.hold().flow
        let reply = try bench.resolve(answer)
        #expect(reply.ends.flatMap(\.flows) == drawn)
        #expect(bench.tell(answer, .replied(reply)) == .redraw)
        #expect(try bench.prompt.flows == [late])
        #expect(try bench.prompt.hold != answer.prompt.hold)
        #expect(try bench.press(.allowOnce) == nil)
        bench.wait()
        #expect(try bench.press(.allowOnce)?.prompt.flows == [late])
    }

    // MARK: One at a time

    @Test func `no second answer is given while one is out, for this hold or the next`() throws {
        var bench = try HoldPanelTests.ready()
        let answer = try Self.answer(.allowOnce, &bench)
        bench.wait(seconds: 2)
        #expect(try bench.press(.allowOnce) == nil)
        #expect(try bench.press(.keepStopped) == nil)
        #expect(try bench.setAddingToScope(true) == nil)

        // The hold times out with its answer still on the way, and the next one is on the panel.
        try bench.hold(to: "other.example")
        bench.wait(seconds: 28)
        #expect(bench.endDue() == .redraw)
        bench.wait()
        #expect(try bench.prompt.hold != answer.prompt.hold)
        #expect(try bench.press(.keepStopped) == nil)

        // What came of the first is not said on the second, and lets the second be answered.
        #expect(bench.tell(answer, .refused) == nil)
        #expect(bench.panel.refusal == nil)
        #expect(try bench.press(.keepStopped) != nil)
    }

    // MARK: Too late

    /// An answer that was on its way when the hold ended by itself, and what is said of it.
    struct Late: Sendable, CustomTestStringConvertible {
        let choice: HoldChoice
        let isApp: Bool
        let notice: HoldNotice?

        var testDescription: String {
            "\(choice) to \(isApp ? "an app, which passes" : "an agent, which is stopped")"
        }
    }

    static let late: [Late] = [
        Late(choice: .keepStopped, isApp: false, notice: nil),
        Late(choice: .allowOnce, isApp: false, notice: .alreadyStopped),
        Late(choice: .allowForSession, isApp: false, notice: .alreadyStoppedNotForSession),
        Late(choice: .addToScope, isApp: false, notice: .alreadyStoppedNotAdded),
        Late(choice: .keepStopped, isApp: true, notice: .alreadyWentThrough),
        Late(choice: .allowOnce, isApp: true, notice: nil),
        Late(choice: .addToScope, isApp: true, notice: .alreadyWentThroughNotAdded),
    ]

    /// Whichever comes first: the end of the hold, or the reply that carries it.
    @Test(arguments: late, [true, false])
    func `an answer that came too late is told what happened, unless that is what it asked for`(
        _ row: Late,
        endComesFirst: Bool
    ) throws {
        var bench = try HoldPanelTests.ready(row.isApp ? Held.app() : nil)
        let answer = try Self.answer(row.choice, &bench)
        bench.wait(seconds: 30)
        let change: HoldPanel.Change?
        if endComesFirst {
            // What would be said waits for the reply: the answer may have been taken all the same.
            let ended = bench.endDue()
            #expect(ended == (row.notice == nil ? .close : nil))
            let reply = try bench.resolve(answer)
            #expect(reply.result == .notWaiting)
            let told = bench.tell(answer, .replied(reply))
            #expect((told == nil) == (row.notice == nil))
            change = ended ?? told
        } else {
            change = try bench.tell(answer, .replied(bench.resolve(answer)))
        }
        guard let notice = row.notice else {
            #expect(change == .close)
            #expect(bench.panel.content == nil)
            return
        }
        #expect(change == .redraw)
        #expect(bench.panel.content == .notice(notice))
        #expect(bench.panel.nextMoment == bench.now.steady + 4 * PanelBench.second)
        bench.wait(microseconds: 4 * PanelBench.second - 1)
        #expect(bench.panel.advance(to: bench.now.steady) == nil)
        bench.wait(microseconds: 1)
        #expect(bench.panel.advance(to: bench.now.steady) == .close)
        #expect(bench.panel.content == nil)
    }

    /// The app may look at its queue at 0:00 while the word of an answer that was taken just before is on its way. The
    /// hold did not end by itself, and nothing says that it did.
    @Test(arguments: late)
    func `an answer that was taken is not said to have come too late, though the app's own look came first`(
        _ row: Late
    ) throws {
        var bench = try HoldPanelTests.ready(row.isApp ? Held.app() : nil)
        let answer = try Self.answer(row.choice, &bench)
        var decider = bench
        let reply = try decider.resolve(answer)
        #expect(reply.result == .taken)

        bench.wait(seconds: 30)
        let ended = bench.endDue()
        #expect(ended == (row.notice == nil ? .close : nil))
        #expect(try row.notice == nil || bench.prompt == answer.prompt)
        bench.queue.follow(reply)
        let told = bench.tell(answer, .replied(reply))
        #expect((ended ?? told) == .close)
        #expect(bench.panel.content == nil)
    }

    /// Nor does the panel say so of the next hold, or stand in its way.
    @Test func `a hold that comes while the reply is awaited is shown at once`() throws {
        var bench = try HoldPanelTests.ready()
        let answer = try Self.answer(.allowOnce, &bench)
        bench.wait(seconds: 30)
        #expect(bench.endDue() == nil)
        #expect(try bench.press(.keepStopped) == nil)
        #expect(try bench.hold(to: "other.example").change == .redraw)
        #expect(try bench.prompt == bench.queue.prompt)
        #expect(try bench.tell(answer, .replied(bench.resolve(answer))) == nil)
        #expect(try bench.prompt == bench.queue.prompt)
    }

    @Test func `an answer nobody could be told of is said to have come too late once the hold is over`() throws {
        var bench = try HoldPanelTests.ready()
        let answer = try Self.answer(.allowForSession, &bench)
        bench.wait(seconds: 30)
        #expect(bench.endDue() == nil)
        #expect(bench.tell(answer, .refused) == .redraw)
        #expect(bench.panel.content == .notice(.alreadyStoppedNotForSession))
    }

    /// The person may have set an agent's connections to go through when nobody answers.
    @Test func `an Allow for this session that came after the connection went through says nothing new is allowed`()
        throws
    {
        let usual = PolicySettings.standard
        var bench = try PanelBench(settings: PolicySettings(
            noteFrom: usual.noteFrom, holdFrom: usual.holdFrom, holdTimeoutSeconds: usual.holdTimeoutSeconds,
            holdCapSeconds: usual.holdCapSeconds, agentTimeout: .pass, appTimeout: usual.appTimeout
        ))
        try bench.hold()
        bench.wait()
        let answer = try Self.answer(.allowForSession, &bench)
        bench.wait(seconds: 30)
        #expect(try bench.tell(answer, .replied(bench.resolve(answer))) == .redraw)
        #expect(bench.panel.content == .notice(.alreadyWentThroughNotForSession))
    }

    /// Its countdown runs, so it is not kept waiting behind a line about another.
    @Test func `the next hold takes the place of what is said of the last`() throws {
        var bench = try HoldPanelTests.ready()
        let answer = try Self.answer(.allowOnce, &bench)
        bench.wait(seconds: 30)
        _ = try bench.tell(answer, .replied(bench.resolve(answer)))
        #expect(bench.panel.content == .notice(.alreadyStopped))
        #expect(try bench.hold(to: "other.example").change == .redraw)
        #expect(try bench.prompt == bench.queue.prompt)
        #expect(bench.panel.nextMoment == nil)
    }

    /// Whoever decides says that it has ended before its end is on the panel's queue. Nothing is asked again of a hold
    /// that is over.
    @Test func `a hold that does not wait any more takes no other answer`() throws {
        var bench = try HoldPanelTests.ready()
        let answer = try Self.answer(.allowOnce, &bench)
        var decider = bench
        decider.wait(seconds: 30)
        let ends = decider.queue.advance(to: decider.now)
        let reply = try decider.resolve(answer)
        #expect(reply.result == .notWaiting)
        #expect(reply.ends.isEmpty)
        #expect(bench.tell(answer, .replied(reply)) == nil)
        bench.wait(seconds: 2)
        #expect(try bench.press(.keepStopped) == nil)
        bench.queue.follow(ends)
        #expect(bench.panel.follow(bench.queue, ends: ends, at: bench.now.steady) == .redraw)
        #expect(bench.panel.content == .notice(.alreadyStopped))
    }

    @Test func `a pause while an answer is out closes the panel with nothing said`() throws {
        var bench = try HoldPanelTests.ready()
        _ = try Self.answer(.allowOnce, &bench)
        let ends = try bench.queue.pause(.agent(key: Held.agent), at: bench.now)
        #expect(bench.panel.follow(bench.queue, ends: ends, at: bench.now.steady) == .close)
    }

    // MARK: Not carried out

    @Test func `a change that was refused is said on the hold, which can be answered again`() throws {
        var bench = try HoldPanelTests.ready()
        let answer = try Self.answer(.allowForSession, &bench)
        #expect(bench.tell(answer, .refused) == .redraw)
        #expect(bench.panel.refusal == .changeRefused)
        #expect(try bench.prompt == bench.queue.prompt)
        // The second click of a double click; to stop it needs no wait.
        #expect(try bench.press(.allowOnce) == nil)
        var other = bench
        #expect(try other.press(.keepStopped) != nil)
        bench.wait()
        #expect(try bench.press(.allowOnce) != nil)
        #expect(bench.panel.refusal == nil)
    }

    /// The line says that the person can allow it once or keep it stopped, so both are there to be pressed. They come
    /// under the pointer, so the second click of a double click presses neither.
    @Test func `an Add to scope that was refused brings the answers back`() throws {
        var bench = try HoldPanelTests.ready()
        let answer = try Self.answer(.addToScope, &bench)
        #expect(bench.tell(answer, .refused) == .redraw)
        #expect(bench.panel.refusal == .changeRefused)
        #expect(!bench.panel.isAddingToScope)
        #expect(try bench.press(.keepStopped) == nil)
        #expect(try bench.press(.allowOnce) == nil)
        bench.wait()
        var other = bench
        #expect(try other.press(.keepStopped) != nil)
        #expect(try bench.press(.allowOnce) != nil)
    }

    @Test func `a refusal does not speak of allowing once where nothing waits to be`() throws {
        var bench = try HoldPanelTests.ready()
        for flow in try bench.prompt.flows {
            bench.close(flow)
        }
        bench.wait()
        let answer = try Self.answer(.allowForSession, &bench)
        #expect(bench.tell(answer, .refused) == .redraw)
        #expect(bench.panel.refusal == .changeRefusedNothingWaits)
    }

    @Test func `a grant that did not fit is a change that was refused`() throws {
        var bench = try HoldPanelTests.ready()
        let answer = try Self.answer(.allowForSession, &bench)
        // Issued after the moment it is used at, as when the Mac's clock was set back between the two.
        let change = try answer.prompt.change(
            for: .allowForSession, at: bench.now.wall.adding(microseconds: 60 * PanelBench.second),
            with: Held.compiler(), startingFrom: .custom
        ) { bench.id() }
        guard case let .grant(grant)? = change else { throw PanelBenchFailure.noGrant }
        let reply = bench.queue.resolve(
            HoldResolution(answer.prompt, answer: .allowForSession(grant)), at: bench.now,
            newHold: HoldID(rawValue: bench.id())
        )
        #expect(reply.result == .grantDoesNotFit)
        #expect(bench.tell(answer, .replied(reply)) == .redraw)
        #expect(bench.panel.refusal == .changeRefused)
    }

    /// The flows closed on the way. That is not a refused change, and the prompt's own words say what happened.
    @Test func `an Allow once with nothing left to let go can be answered again, with no refusal said`() throws {
        var bench = try HoldPanelTests.ready()
        let answer = try Self.answer(.allowOnce, &bench)
        for flow in answer.prompt.flows {
            bench.close(flow)
        }
        let reply = try bench.resolve(answer)
        #expect(reply.result == .choiceNotOffered)
        #expect(bench.tell(answer, .replied(reply)) == .redraw)
        #expect(bench.panel.refusal == nil)
        bench.wait()
        #expect(try bench.press(.allowForSession) != nil)
    }
}
