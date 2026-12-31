// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightCore
import SightExplain
import SightNet
import SightPolicy
@testable import SightPresentation
import Testing

/// What macOS tells of the hold prompt's window reaches the rules about clicks (`HoldPromptFeed`, `HoldSight`,
/// `HoldPanel`), and what VoiceOver says and when.
@Suite(.hangCeiling)
@MainActor
struct HoldPromptFeedSightTests {
    static let moved = "This may have moved or been hidden. Keep it stopped, or wait a second."
    static let movedInStep = "This may have moved or been hidden. Add it in a second, or go back."

    /// A bench with a hold that has stood for two seconds, so that every answer counts.
    private static func standing() throws -> FeedBench {
        let bench = FeedBench()
        try bench.hold()
        bench.pass(seconds: 2)
        #expect(bench.state?.heldBack == nil)
        return bench
    }

    // MARK: Moved

    @Test func `a window that moved holds back what allows, and a line says so`() async throws {
        let bench = try Self.standing()
        bench.feed.windowStands(at: FeedBench.frame.offsetBy(dx: 0, dy: -40))
        #expect(bench.state?.heldBack?.spoken == Self.moved)
        #expect(try await !bench.allowOnceCounts())
        bench.pass()
        #expect(try await bench.allowOnceCounts())
    }

    @Test func `the line stands over the step for the scope too, in the step's own words`() throws {
        let bench = try Self.standing()
        try bench.setAddingToScope(true)
        #expect(bench.state?.heldBack == nil)
        bench.feed.windowStands(at: FeedBench.frame.offsetBy(dx: 0, dy: -40))
        #expect(bench.state?.heldBack?.spoken == Self.movedInStep)
        try bench.setAddingToScope(false)
        #expect(bench.state?.heldBack?.spoken == Self.moved)
    }

    @Test func `a window that only grew downward has not moved`() throws {
        let bench = try Self.standing()
        var frame = FeedBench.frame
        frame.origin.y -= 80
        frame.size.height += 80
        bench.feed.windowStands(at: frame)
        #expect(bench.state?.heldBack == nil)
    }

    /// The case the frame alone would miss: the displays changed, and the panel stands where it stood.
    @Test func `displays that change count as a move even where the window stays`() async throws {
        let bench = try Self.standing()
        bench.feed.displaysChanged(windowAt: FeedBench.frame)
        #expect(bench.state?.heldBack?.spoken == Self.moved)
        #expect(try await !bench.allowOnceCounts())
        bench.pass()
        #expect(try await bench.allowOnceCounts())
    }

    // MARK: Covered

    @Test func `while macOS says nothing of the window can be seen, no second is counted down`() async throws {
        let bench = try Self.standing()
        bench.feed.windowIsSeen(false)
        #expect(bench.feed.nextLook != bench.now.steady + FeedBench.second)
        // Past the deadline it had. The cap goes on: no hold lasts longer than a minute, seen or not.
        bench.pass(seconds: 40)
        #expect(bench.prompt != nil)
        #expect(try await !bench.allowOnceCounts())

        bench.feed.windowIsSeen(true)
        #expect(bench.countdown == "Stops by itself in 0:18")
        #expect(bench.state?.heldBack?.spoken == Self.moved)
        #expect(try await !bench.allowOnceCounts())
        bench.pass()
        #expect(try await bench.allowOnceCounts())
    }

    @Test func `the same report twice changes nothing`() throws {
        let bench = try Self.standing()
        bench.feed.windowIsSeen(true)
        bench.feed.visibilityChanged(MeterVisibility())
        bench.feed.windowStands(at: FeedBench.frame)
        #expect(bench.state?.heldBack == nil)
        #expect(bench.countdown == "Stops by itself in 0:28")
    }

    /// The covered window has gone. The next hold's is a new one, which nothing is known to hide.
    @Test func `a window that went covered does not leave the next hold out of sight`() throws {
        let bench = FeedBench()
        try bench.hold()
        let closeBy = bench.now.steady + (Int64(PolicySettings.standard.holdCapSeconds) + 1) * FeedBench.second
        bench.pass(seconds: 2)
        bench.feed.windowIsSeen(false)
        // The hold ends by its cap with nobody asked, and the window goes a second later.
        while bench.isUp {
            let next = try #require(bench.feed.nextLook)
            try #require(next > bench.now.steady && next <= closeBy)
            bench.wait(microseconds: next - bench.now.steady)
            bench.feed.look()
        }
        try bench.hold(5151)
        #expect(bench.isUp)
        #expect(bench.countdown == "Stops by itself in 0:30")
        #expect(bench.feed.nextLook == bench.now.steady + FeedBench.second)
    }

    // MARK: Asleep

    @Test func `a hold that comes while the displays sleep waits to be seen, and is told of then`() throws {
        let bench = FeedBench()
        bench.feed.visibilityChanged(MeterVisibility(screensAreAwake: false))
        try bench.hold()
        #expect(bench.isUp)
        #expect(bench.said.isEmpty)
        bench.pass(seconds: 20)
        bench.feed.visibilityChanged(MeterVisibility())
        #expect(bench.countdown == "Stops by itself in 0:30")
        #expect(bench.said.count == 1)
    }

    // MARK: What VoiceOver says

    @Test func `a hold is told of as it comes and at ten seconds, and never in between`() throws {
        let bench = FeedBench()
        try bench.hold()
        let first = "Held. Claude Code tried to reach an address Sight doesn't recognize. Stops by itself in 0:30."
        #expect(bench.said == [first])
        bench.pass(seconds: 19)
        #expect(bench.said == [first])
        bench.pass()
        #expect(bench.said == [first, "Stops by itself in 0:10"])
        bench.pass(seconds: 12)
        #expect(bench.said.count == 2)
        #expect(!bench.isUp)
    }

    /// It waited out of sight for most of its minute. What it is told of with then says how little time is left.
    @Test(arguments: [(50, "0:10"), (52, "0:08"), (59, "0:01")])
    func `a hold that comes with ten seconds left or less is told of once`(_ waited: Int64, _ left: String) throws {
        let bench = FeedBench()
        bench.feed.visibilityChanged(MeterVisibility(screensAreAwake: false))
        try bench.hold()
        bench.pass(seconds: waited)
        #expect(bench.said.isEmpty)
        bench.feed.visibilityChanged(MeterVisibility())
        let words = "Held. Claude Code tried to reach an address Sight doesn't recognize. Stops by itself in \(left)."
        #expect(bench.said == [words])
        bench.pass(seconds: 12)
        #expect(bench.said == [words])
        #expect(!bench.isUp)
    }

    /// Any program may be able to cover the window, as often as it likes. Were each time told of, it could talk over
    /// whatever else VoiceOver says.
    @Test func `covering and moving the window again and again tells of nothing`() throws {
        let bench = try Self.standing()
        for turn in 0 ..< 20 {
            bench.feed.windowIsSeen(false)
            bench.pass(microseconds: 50000)
            bench.feed.windowIsSeen(true)
            bench.feed.windowStands(at: FeedBench.frame.offsetBy(dx: turn.isMultiple(of: 2) ? 30 : 0, dy: 0))
            bench.pass(microseconds: 450_000)
        }
        #expect(bench.said.count == 1)
    }

    /// The person is not told that ten seconds are left twice, though a covering gave the hold a new countdown.
    @Test func `the last ten seconds are told of once`() throws {
        let bench = FeedBench()
        try bench.hold()
        bench.pass(seconds: 22)
        #expect(bench.said.count == 2)
        bench.feed.windowIsSeen(false)
        bench.feed.windowIsSeen(true)
        #expect(bench.countdown == "Stops by itself in 0:30")
        bench.pass(seconds: 25)
        #expect(bench.said.count == 2)
    }

    // MARK: Whatever happens

    /// Seeded runs of everything that can happen, in any order. After each: the window is up exactly while there is
    /// something in it or its second runs, and the feed never means to look at a moment that has passed (`pass`).
    @Test(arguments: 0 ..< 40)
    func `the window is up exactly while it should be`(_ seed: UInt64) async throws {
        var random = SplitMix64(seed: seed)
        let bench = FeedBench()
        var open: [ConnectionID] = []
        bench.outcome = { bench, answer in
            switch answer.choice {
            case .keepStopped: try bench.decide(answer, .keepStopped)
            case .allowOnce: try bench.decide(answer, .allowOnce(answer.prompt.flows))
            case .allowForSession: .refused
            case .addToScope: .mustReadAgain
            }
        }
        for _ in 0 ..< 120 {
            switch Int.random(in: 0 ..< 5, using: &random) {
            case 0:
                let host = ["files.drop.example", "other.example"].randomElement(using: &random) ?? Held.host
                try open.append(bench.hold(Int32.random(in: 4242 ... 4244, using: &random), to: host))
            case 1: Self.macOSSaysSomething(to: bench, &random)
            case 2:
                try Self.personPresses(on: bench, &random)
                await Task.yield()
            case 3 where !open.isEmpty: bench.close(open.removeLast())
            default: bench.pass(microseconds: Int64.random(in: 1 ... 9_000_000, using: &random))
            }
            #expect(bench.isUp == (bench.feed.shown != nil || bench.feed.keepsHeight))
        }
    }

    private static func macOSSaysSomething(to bench: FeedBench, _ random: inout SplitMix64) {
        let isYes = Bool.random(using: &random)
        switch Int.random(in: 0 ..< 3, using: &random) {
        case 0: bench.feed.windowIsSeen(isYes)
        case 1: bench.feed.visibilityChanged(MeterVisibility(screensAreAwake: isYes))
        default: bench.feed.displaysChanged(windowAt: FeedBench.frame)
        }
    }

    private static func personPresses(on bench: FeedBench, _ random: inout SplitMix64) throws {
        guard let prompt = bench.prompt else { return }
        switch Int.random(in: 0 ..< 4, using: &random) {
        case 0: bench.feed.actions.pause(prompt.id)
        case 1: bench.feed.actions.setAddingToScope(Bool.random(using: &random), prompt.id)
        default: try bench.press(prompt.choices.randomElement(using: &random)?.answer ?? .keepStopped)
        }
    }
}
