// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightCore
import SightExplain
import SightPolicy
@testable import SightPresentation
import SightUI
import Testing

/// What the hold prompt's window draws and when it comes and goes (`HoldPromptFeed`; views.md §12.14).
@MainActor
struct HoldPromptFeedTests {
    // MARK: A hold comes and goes

    @Test func `a hold brings the window, with the words the app makes of it`() throws {
        let bench = FeedBench()
        #expect(bench.feed.shown == nil)
        #expect(bench.feed.nextLook == nil)
        try bench.hold()
        #expect(bench.changes == [.show])
        #expect(bench.prompt?.sentence.spoken == "Claude Code tried to reach an address Sight doesn't recognize.")
        #expect(bench.prompt?.who.tool?.spoken == "through curl")
        #expect(bench.prompt?.choices.map(\.answer) == [.keepStopped, .allowOnce, .allowForSession])
        #expect(try bench.state == HoldPromptState(countdown: #require(bench.state).countdown))
        #expect(bench.countdown == "Stops by itself in 0:30")
    }

    @Test func `the countdown reads a second less at each whole second, and nothing else is made again`() throws {
        let bench = FeedBench()
        try bench.hold()
        let content = bench.prompt
        for left in (1 ..< 30).reversed() {
            #expect(bench.feed.nextLook == bench.now.steady + FeedBench.second)
            bench.pass()
            #expect(bench.countdown == "Stops by itself in 0:" + String(format: "%02d", left))
        }
        #expect(bench.prompt == content)
        #expect(bench.wordings == 1)
        #expect(bench.changes == [.show])
    }

    /// A look between two seconds moves none of them: the next is the deadline's, not a second from the look.
    @Test func `a look in between puts the next second off by nothing`() throws {
        let bench = FeedBench()
        try bench.hold()
        let start = bench.now.steady
        bench.wait(microseconds: 300_000)
        bench.feed.look()
        #expect(bench.countdown == "Stops by itself in 0:30")
        #expect(bench.feed.nextLook == start + FeedBench.second)
    }

    /// N5: a click that was on its way to an answer lands on the window, which is clear, and not on what is beneath.
    @Test func `once a prompt has gone, the window stands a second longer, as high as it was and clear`() throws {
        let bench = FeedBench()
        try bench.hold()
        #expect(!bench.feed.keepsHeight)
        bench.pass(seconds: 30)
        #expect(bench.feed.shown == nil)
        #expect(bench.isUp)
        #expect(bench.feed.keepsHeight)
        #expect(bench.changes == [.show, .redraw])
        bench.pass(microseconds: FeedBench.second - 1)
        #expect(bench.isUp)
        bench.pass(microseconds: 1)
        #expect(bench.changes == [.show, .redraw, .close])
        #expect(!bench.feed.keepsHeight)
        #expect(bench.feed.nextLook == nil)
    }

    @Test func `a hold that comes in that second takes the window as it stands`() throws {
        let bench = FeedBench()
        try bench.hold()
        bench.pass(seconds: 30)
        bench.pass(microseconds: 500_000)
        try bench.hold(5151)
        #expect(bench.changes == [.show, .redraw, .redraw])
        #expect(!bench.feed.keepsHeight)
        bench.pass(seconds: 5)
        #expect(bench.isUp)
        #expect(bench.countdown == "Stops by itself in 0:25")
    }

    @Test func `the next hold takes the last one's place, in the same window`() async throws {
        let bench = FeedBench()
        try bench.hold()
        try bench.hold(to: "other.example")
        let first = try #require(bench.prompt)
        bench.outcome = { try $0.decide($1, .keepStopped) }
        bench.pass()
        try bench.press(.keepStopped)
        await bench.answered()
        let second = try #require(bench.prompt)
        #expect(second.id != first.id)
        #expect(second.place.name.text.spoken == "other.example")
        #expect(bench.changes == [.show])
        #expect(!bench.feed.keepsHeight)
    }

    // MARK: Answers

    @Test func `an answer carries the prompt that was drawn, once it has stood for a second`() async throws {
        let bench = FeedBench()
        let flow = try bench.hold()
        bench.outcome = { try $0.decide($1, .allowOnce($1.prompt.flows)) }
        bench.pass(microseconds: FeedBench.second - 1)
        try bench.press(.allowOnce)
        bench.wait(microseconds: 1)
        try bench.press(.allowOnce)
        // The feed goes on drawing the hold until word of it comes.
        #expect(bench.prompt != nil)
        await bench.answered()
        #expect(bench.answers.map(\.choice) == [.allowOnce])
        #expect(bench.answers.map(\.prompt.flows) == [[flow]])
        #expect(bench.answers.map(\.adding) == [nil])
        #expect(bench.feed.shown == nil)
        #expect(bench.feed.keepsHeight)
    }

    @Test func `a press for a hold that is not drawn does nothing`() async throws {
        let bench = FeedBench()
        try bench.hold()
        bench.pass()
        bench.feed.actions.answer(.keepStopped, HoldID(rawValue: UUID()))
        bench.feed.actions.pause(HoldID(rawValue: UUID()))
        bench.feed.actions.setAddingToScope(true, HoldID(rawValue: UUID()))
        for _ in 0 ..< 100 {
            await Task.yield()
        }
        #expect(bench.answers.isEmpty)
        #expect(bench.paused.isEmpty)
        #expect(bench.state?.isAddingToScope == false)
    }

    /// N4: the answer names what the step's own sentence named, from the very words that were drawn.
    @Test func `an Add to scope carries what its step named`() async throws {
        let bench = FeedBench()
        try bench.hold(to: "api.github.com")
        try bench.setAddingToScope(true)
        #expect(bench.state?.isAddingToScope == true)
        #expect(bench.prompt?.scopeStep?.sentence.spoken
            == "Adds GitHub, with every address of its own, to Claude Code's scope for acme-api.")
        bench.pass()
        try bench.press(.addToScope)
        await bench.answered()
        let answer = try #require(bench.answers.first)
        let compiler = try #require(HoldSampleFacts.compiler)
        #expect(answer.choice == .addToScope)
        #expect(answer.adding != nil)
        #expect(answer.adding == answer.prompt.reach(of: .addToScope, with: compiler))
    }

    /// The compiler was another by the time of the click: the words are made anew, though the prompt is as it was.
    @Test func `a step that must be read again has its words made again, and says so`() async throws {
        let bench = FeedBench()
        try bench.hold()
        try bench.setAddingToScope(true)
        bench.pass()
        bench.outcome = { _, _ in .mustReadAgain }
        let before = bench.wordings
        try bench.press(.addToScope)
        await bench.answered()
        #expect(bench.wordings == before + 1)
        #expect(bench.state?.isAddingToScope == true)
        #expect(bench.state?.lines.map(\.spoken) == [HoldNotice.stepChanged.sentence.text])
    }

    @Test func `an answer that could not be carried out leaves the hold, with a line that says so`() async throws {
        let bench = FeedBench()
        try bench.hold()
        bench.pass()
        try bench.press(.allowForSession)
        await bench.answered()
        #expect(bench.state?.lines.map(\.spoken) == [HoldNotice.changeRefused.sentence.text])
        #expect(bench.changes == [.show])
    }

    /// The deadline passes while the answer is on its way. The hold stands until the reply is in, and then a notice
    /// takes its place, in a window that keeps the prompt's height for a second and goes a second after the notice.
    @Test func `an answer that came too late leaves a notice, and the window goes after it`() async throws {
        let bench = FeedBench()
        try bench.hold()
        bench.pass(microseconds: 30 * FeedBench.second - 1000)
        bench.outcome = { try $0.decide($1, .allowOnce($1.prompt.flows)) }
        try bench.press(.allowOnce)
        bench.pass(microseconds: 1000)
        #expect(bench.prompt != nil)
        await bench.answered()
        #expect(bench.notice == HoldNotice.alreadyStopped.sentence.text)
        #expect(bench.said.last == HoldNotice.alreadyStopped.sentence.text)
        #expect(bench.feed.keepsHeight)
        #expect(bench.changes == [.show, .redraw])
        bench.pass()
        #expect(!bench.feed.keepsHeight)
        #expect(bench.changes == [.show, .redraw, .redraw])
        bench.pass(seconds: 3)
        #expect(bench.feed.shown == nil)
        #expect(bench.isUp)
        bench.pass()
        #expect(bench.changes == [.show, .redraw, .redraw, .redraw, .close])
    }

    @Test func `a press on the pause pauses whoever holds, and the hold ends by it`() throws {
        let bench = FeedBench()
        try bench.hold()
        try bench.feed.actions.pause(#require(bench.prompt).id)
        #expect(bench.paused.isEmpty)
        bench.pass()
        try bench.feed.actions.pause(#require(bench.prompt).id)
        #expect(bench.paused.count == 1)
        #expect(bench.feed.shown == nil)
    }

    // MARK: Words that change, and words there are none for

    @Test func `words that say something else make the answers that allow wait again`() async throws {
        let bench = FeedBench()
        try bench.hold()
        bench.pass()
        bench.feed.factsChanged()
        try bench.press(.allowOnce)
        await bench.answered()
        #expect(bench.answers.count == 1, "the same words make nothing wait")

        bench.pass()
        bench.hasSinceExited = true
        bench.feed.factsChanged()
        #expect(bench.prompt?.choices.first?.consequence.spoken
            == "Nothing leaves. What its session left running keeps working.")
        try bench.press(.allowOnce)
        bench.pass()
        #expect(bench.answers.count == 1)
        try bench.press(.allowOnce)
        await bench.answered(2)
    }

    /// Nothing is drawn of a hold with no words, so nobody can answer it, and a window with nothing in it never comes.
    @Test func `a hold no words can be made for is not shown, and the next one is`() throws {
        let bench = FeedBench()
        bench.canWord = false
        try bench.hold()
        #expect(bench.feed.shown == nil)
        #expect(bench.changes.isEmpty)
        #expect(bench.said.isEmpty)
        // Not with a later change either: a part of its first second passed with nothing on the screen.
        bench.canWord = true
        try bench.hold()
        #expect(bench.changes.isEmpty)
        #expect(bench.wordings == 1)
        bench.pass(seconds: 30)
        #expect(bench.feed.nextLook == nil)
        try bench.hold(5151)
        #expect(bench.changes == [.show])
        #expect(bench.prompt != nil)
    }

    @Test func `printing or dumping what is shown gives none of its words`() throws {
        let bench = FeedBench()
        try bench.hold()
        let shown = try #require(bench.feed.shown)
        for value in [shown, .notice(ActivityCellText(HoldNotice.alreadyStopped.sentence))] {
            var printed = String(describing: value) + String(reflecting: value)
            dump(value, to: &printed)
            for word in ["Claude", "example", "curl", "stopped", "acme"] {
                #expect(!printed.contains(word))
            }
        }
    }

    // MARK: Its own timer

    /// The feed waits as long as it says, looks, and waits again, with nobody else calling: every second of the
    /// countdown is drawn once, the hold ends at its deadline, and then it looks no more.
    @Test func `it looks by itself whenever there is something to do, and only then`() async throws {
        let clock = PassingClock()
        let bench = FeedBench(wait: { await clock.pass($0) })
        clock.bench = bench
        try bench.hold()
        for _ in 0 ..< 10000 where bench.changes.last != .close {
            await Task.yield()
        }
        #expect(bench.changes == [.show, .redraw, .close])
        #expect(clock.waits == Array(repeating: .seconds(1), count: 31))
        #expect(clock.countdowns == (1 ... 30).reversed().map {
            "Stops by itself in 0:" + String(format: "%02d", $0)
        } + [nil])
    }
}

/// A wait that lets the bench's time pass at once, and keeps what was drawn before each.
@MainActor
private final class PassingClock {
    weak var bench: FeedBench?
    private(set) var waits: [Duration] = []
    private(set) var countdowns: [String?] = []

    func pass(_ time: Duration) {
        guard let bench, !Task.isCancelled else { return }
        waits.append(time)
        countdowns.append(bench.countdown)
        bench.wait(microseconds: Int64(time / .microseconds(1)))
    }
}
