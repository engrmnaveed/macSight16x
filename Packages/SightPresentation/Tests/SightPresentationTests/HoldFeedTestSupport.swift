// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightCore
import SightExplain
import SightNet
import SightPolicy
@testable import SightPresentation
import SightUI
import Testing

/// A window that does what the feed says and reports back as the app's does, on a clock moved by hand, with a list of
/// what VoiceOver was told. Nothing is on a screen, and no timer runs unless a test passes one.
@MainActor
final class FeedBench: HoldPromptSource {
    static let second = PanelBench.second
    static let frame = CGRect(x: 100, y: 300, width: 440, height: 500)

    private(set) var now = PanelBench().now

    /// What the feed told the window, and whether that is on the screen.
    private(set) var changes: [HoldPanel.Change] = []
    private(set) var isUp = false
    /// What VoiceOver was told.
    private(set) var said: [String] = []

    /// How often words were made, and what for them there is: none, or those of a program that has exited.
    private(set) var wordings = 0
    var canWord = true
    var hasSinceExited = false

    private(set) var answers: [PromptAnswer] = []
    private(set) var paused: [ActorRef] = []
    /// Whether a pause ends the holds it covers, as it does in the product. A test that only asks whether a press on it
    /// counts can switch that off, and ask again.
    var pauseEndsHolds = true
    /// What comes of an answer, worked out as it is carried out.
    var outcome: (FeedBench, PromptAnswer) throws -> HoldAnswering.Outcome = { _, _ in .refused }
    /// Whether the change of an answer could not be taken back whole.
    var mustSendAgain = false

    private var made = 0
    private let wait: @Sendable (Duration) async throws -> Void

    private(set) lazy var feed: HoldPromptFeed = {
        let feed = HoldPromptFeed(
            queue: HoldQueue(settings: .standard, sight: .inSight),
            source: self,
            formatter: ActivityDemoTests.formatter,
            wait: wait
        )
        feed.onChange = { [weak self] in self?.window($0) }
        feed.onAnnounce = { [weak self] in self?.said.append($0) }
        feed.pressAge = { [weak self] in self?.pressAge ?? 0 }
        return feed
    }()

    /// A bench whose feed never looks by itself, or waits as a test says.
    init(
        wait: @escaping @Sendable (Duration) async throws -> Void = { _ in try await Task.sleep(for: .seconds(3600)) }
    ) {
        self.wait = wait
    }

    private func window(_ change: HoldPanel.Change) {
        changes.append(change)
        switch change {
        case .show:
            #expect(!isUp, "a window that is up was told to come")
            isUp = true
            stall(microseconds: comingTakes)
            feed.windowCame(at: Self.frame)
        case .redraw:
            #expect(isUp, "a window that is not up was told to draw")
        case .close:
            #expect(isUp, "a window that is not up was told to go")
            isUp = false
        }
    }

    // MARK: Time

    /// How long the window takes to come: to be made, laid out and put in front.
    var comingTakes: Int64 = 0
    /// How long the main thread takes until it draws what changed, which it does at the end of its turn.
    var drawingTakes: Int64 = 0
    /// How long ago the press that is being handled was made.
    var pressAge: Int64 = 0

    /// Moves the clock and nothing else: the main thread is busy, or waits for nothing.
    func stall(microseconds: Int64) {
        now = HoldMoment(steady: now.steady + microseconds, wall: now.wall.adding(microseconds: microseconds))
    }

    /// The main thread's turn ends: what changed in it is drawn.
    func endTurn() {
        guard feed.awaitsDrawing else { return }
        stall(microseconds: drawingTakes)
        feed.windowDrew()
        #expect(!feed.awaitsDrawing)
    }

    /// Ends the turn and moves the clock.
    func wait(microseconds: Int64) {
        endTurn()
        stall(microseconds: microseconds)
    }

    /// Lets time pass as the feed's own timer does: it looks whenever it said it has something to do.
    func pass(microseconds: Int64) {
        let end = now.steady + microseconds
        while let next = feed.nextLook, next <= end {
            wait(microseconds: next - now.steady)
            feed.look()
            #expect(feed.nextLook.map { $0 > now.steady } ?? true, "it would look again at once, and again")
        }
        wait(microseconds: end - now.steady)
    }

    func pass(seconds: Int64 = 1) {
        pass(microseconds: seconds * Self.second)
    }

    // MARK: Flows

    private func id() -> UUID {
        made += 1
        return UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012x", made)) ?? UUID()
    }

    /// The program opens a connection that is held.
    @discardableResult
    func hold(_ pid: Int32 = 4242, to host: String = Held.host) throws -> ConnectionID {
        let flow = ConnectionID(rawValue: id()), hold = HoldID(rawValue: id())
        let held = try Held.flow(flow, by: Held.session(pid), to: host, at: now)
        feed.update { queue, _ in queue.hold(held, newHold: hold).ends }
        return flow
    }

    func close(_ flow: ConnectionID) {
        feed.update { queue, now in queue.flowClosed(flow, at: now) }
    }

    // MARK: What is drawn

    var prompt: HoldPromptContent? {
        guard case let .hold(prompt, _)? = feed.shown else { return nil }
        return prompt
    }

    var state: HoldPromptState? {
        guard case let .hold(_, state)? = feed.shown else { return nil }
        return state
    }

    var countdown: String? {
        state?.countdown.spoken
    }

    /// The words of a notice.
    var notice: String? {
        guard case let .notice(words)? = feed.shown else { return nil }
        return words.spoken
    }

    // MARK: The person

    /// A press on an answer of the prompt that is drawn.
    func press(_ answer: HoldPromptContent.Answer) throws {
        try feed.actions.answer(answer, #require(prompt).id)
    }

    func setAddingToScope(_ isAdding: Bool) throws {
        try feed.actions.setAddingToScope(isAdding, #require(prompt).id)
    }

    /// Waits until as many answers were carried out, and the feed took in what came of the last.
    func answered(_ count: Int = 1) async {
        for _ in 0 ..< 10000 where answers.count < count {
            await Task.yield()
        }
        #expect(answers.count == count)
    }

    /// Whether a press on Allow once counts now.
    func allowOnceCounts() async throws -> Bool {
        try await counts(.allowOnce)
    }

    /// Whether a press on an answer counts now. An answer is carried out in a task of its own, so a press that counted
    /// is known only once such a task had its turn.
    func counts(_ answer: HoldPromptContent.Answer) async throws -> Bool {
        let before = answers.count
        try press(answer)
        for _ in 0 ..< 100 where answers.count == before {
            await Task.yield()
        }
        return answers.count > before
    }

    /// Answers a hold on the feed's queue as whoever decides does, and gives the outcome.
    func decide(_ answer: PromptAnswer, _ resolution: HoldResolution.Answer) throws -> HoldAnswering.Outcome {
        var reply: HoldReply?
        let newHold = HoldID(rawValue: id())
        feed.update { queue, now in
            let made = queue.resolve(HoldResolution(answer.prompt, answer: resolution), at: now, newHold: newHold)
            reply = made
            return made.ends
        }
        return try .replied(#require(reply))
    }

    // MARK: HoldPromptSource

    func words(of prompt: HoldPrompt) -> HoldText? {
        wordings += 1
        guard canWord else { return nil }
        do {
            var facts = try HoldSampleFacts.agent()
            facts.tool = .named(ObservedString("curl"))
            facts.hasSinceExited = hasSinceExited
            return try facts.text(of: prompt)
        } catch {
            Issue.record("no words: \(error)")
            return nil
        }
    }

    func carryOut(_ answer: PromptAnswer, at _: HoldMoment) async -> HoldAnswering.Result {
        answers.append(answer)
        guard let policy = Held.admitted, let outcome = try? outcome(self, answer) else {
            preconditionFailure("the sample policy or an outcome was refused")
        }
        return HoldAnswering.Result(outcome: outcome, policy: policy, mustSendAgain: mustSendAgain)
    }

    func pause(_ actor: ActorRef, at _: HoldMoment) {
        paused.append(actor)
        guard pauseEndsHolds else { return }
        feed.update { queue, now in queue.pause(actor, at: now) }
    }
}
