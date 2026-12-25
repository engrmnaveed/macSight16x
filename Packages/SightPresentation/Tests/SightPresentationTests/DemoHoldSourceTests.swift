// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightActorsCore
import SightCore
import SightDemo
import SightExplain
import SightNet
import SightPolicy
@testable import SightPresentation
@testable import SightUI
import Testing

/// How much time has passed since 09:40:13, as a test moves it.
@MainActor
private final class HandMovedTime {
    var passed: Duration = .zero
}

/// The hold prompt of demo mode, from the sample day to what its window draws, joined as the app joins it
/// (`--demo-hold`, `DemoHoldSource`; views.md §12.14).
@Suite(.hangCeiling)
@MainActor
struct DemoHoldSourceTests {
    /// The sample hold in a feed, on a clock moved by hand.
    @MainActor
    private final class Bench {
        private let hold: DemoHold
        let source: DemoHoldSource
        let feed: HoldPromptFeed
        private let time = HandMovedTime()
        private(set) var changes: [HoldPanel.Change] = []

        init() throws {
            let context = ActivityDemoTests.context
            let hold = try DemoHold(
                scenario: ActivityDemoTests.scenario,
                activity: ActivityDemoTests.activity(),
                registry: #require(ActivityDemoTests.registry)
            )
            self.hold = hold
            source = DemoHoldSource(
                policy: hold.policy,
                compiler: hold.compiler,
                compile: { try hold.compile($0, generation: $1) },
                words: { hold.words(of: $0, context: context) },
                clock: { [time] in hold.moment(after: time.passed) }
            )
            feed = HoldPromptFeed(
                queue: hold.queue,
                source: source,
                formatter: ActivityDemoTests.formatter,
                wait: { _ in try await Task.sleep(for: .seconds(3600)) }
            )
            source.feed = feed
            feed.onChange = { [weak self] change in
                self?.changes.append(change)
                if change == .show {
                    self?.feed.windowCame(at: CGRect(x: 100, y: 300, width: 440, height: 500))
                }
            }
            feed.start()
        }

        /// What changed is drawn as the main thread's turn ends, and then the time passes.
        func pass(_ time: Duration) {
            if feed.awaitsDrawing {
                feed.windowDrew()
            }
            self.time.passed += time
            feed.look()
        }

        var prompt: HoldPromptContent? {
            guard case let .hold(prompt, _)? = feed.shown else { return nil }
            return prompt
        }

        var state: HoldPromptState? {
            guard case let .hold(_, state)? = feed.shown else { return nil }
            return state
        }

        /// Presses an answer, and waits until the hold is no longer drawn and the policy is as the answer leaves it.
        func answer(_ answer: HoldPromptContent.Answer, changesPolicy: Bool) async throws {
            let before = source.policy
            try feed.actions.answer(answer, #require(prompt).id)
            for _ in 0 ..< 10000 where prompt != nil || changesPolicy && source.policy == before {
                await Task.yield()
            }
            #expect(prompt == nil)
            #expect((source.policy != before) == changesPolicy)
        }
    }

    /// Every word, every reading and every name's place, as the reference images draw them. One thing differs: the
    /// sample day's hold has a fourth signal, the third by its strength (`DemoHoldWordsTests`), so it is the third
    /// reason too, and the frame's third is the last in the details.
    @Test func `the prompt comes as C1b draws it, with 24 seconds left`() throws {
        let bench = try Bench()
        #expect(bench.changes == [.show])
        let shown = try HoldSamplesTests.parts(#require(bench.prompt))
        let drawn = HoldSamplesTests.parts(HoldSamples.upload)
        #expect(shown.map(\.name) == drawn.map(\.name) + ["signal 3"])
        #expect(zip(shown, drawn).filter { $0.text != $1.text }.map(\.0.name) == ["why 2", "signal 2"])
        #expect(shown.last?.text == drawn.last?.text)
        #expect(shown.first { $0.name == "why 2" }?.text == "[New for this agent] read [New for this agent]")
        #expect(bench.state == HoldSamples.state)
    }

    @Test func `with nobody there it stops by itself, and the window goes a second later`() throws {
        let bench = try Bench()
        for _ in 0 ..< 23 {
            bench.pass(.seconds(1))
        }
        #expect(bench.state?.countdown.spoken == "Stops by itself in 0:01")
        bench.pass(.seconds(1))
        #expect(bench.feed.shown == nil)
        bench.pass(.seconds(1))
        #expect(bench.changes == [.show, .redraw, .close])
        #expect(bench.feed.nextLook == nil)
    }

    @Test(arguments: [HoldPromptContent.Answer.keepStopped, .allowOnce])
    func `an answer for these flows alone changes no policy`(_ answer: HoldPromptContent.Answer) async throws {
        let bench = try Bench()
        bench.pass(.seconds(1))
        try await bench.answer(answer, changesPolicy: false)
    }

    @Test func `an answer for the session puts a grant in the policy`() async throws {
        let bench = try Bench()
        let before = bench.source.policy.policy
        bench.pass(.seconds(1))
        try await bench.answer(.allowForSession, changesPolicy: true)
        let after = bench.source.policy.policy
        #expect(after.grants.count == before.grants.count + 1)
        #expect(after.scopes == before.scopes)
    }

    @Test func `an answer for the scope adds to it, and only once its step was up a second`() async throws {
        let bench = try Bench()
        let before = bench.source.policy.policy
        bench.pass(.seconds(1))
        try bench.feed.actions.setAddingToScope(true, #require(bench.prompt).id)
        #expect(bench.prompt?.scopeStep != nil)
        try bench.feed.actions.answer(.addToScope, #require(bench.prompt).id)
        for _ in 0 ..< 100 {
            await Task.yield()
        }
        #expect(bench.source.policy.policy == before)
        bench.pass(.seconds(1))
        try await bench.answer(.addToScope, changesPolicy: true)
        #expect(bench.source.policy.policy.scopes != before.scopes)
        #expect(bench.source.policy.policy.grants == before.grants)
    }

    @Test func `the pause in the prompt ends the hold`() throws {
        let bench = try Bench()
        bench.pass(.seconds(1))
        try bench.feed.actions.pause(#require(bench.prompt).id)
        #expect(bench.prompt == nil)
    }
}
