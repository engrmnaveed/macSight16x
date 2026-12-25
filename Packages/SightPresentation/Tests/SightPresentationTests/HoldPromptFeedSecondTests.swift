// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
import SightExplain
import SightPolicy
@testable import SightPresentation
import SightUI
import Testing

/// The second an answer waits is one in which the person could see what they answer (`HoldPromptFeed`; views.md
/// §12.12). It starts once that is drawn, and a press is judged by when it was made and not by when the main thread got
/// to it. So time the main thread is busy is never taken off the person's second, at either end.
@Suite(.hangCeiling)
@MainActor
struct HoldPromptFeedSecondTests {
    private static let second = FeedBench.second

    // MARK: Drawn late

    @Test(arguments: [0, 300_000, 700_000, 1_000_000, 5_000_000])
    func `the first second starts once the window has come, however long that took`(_ time: Int64) async throws {
        let bench = FeedBench()
        bench.comingTakes = time
        try bench.hold()
        try await Self.countsFromASecondOn(bench, .everything)
    }

    @Test(arguments: [300_000, 700_000, 1_000_000, 5_000_000])
    func `the first second starts once the prompt is drawn, however late the turn ends`(_ time: Int64) async throws {
        let bench = FeedBench()
        bench.drawingTakes = time
        try bench.hold()
        bench.endTurn()
        try await Self.countsFromASecondOn(bench, .everything)
    }

    /// Whatever starts the second again starts it at its drawing, with Keep stopped counting all the while where the
    /// second is only of the answers that allow.
    @Test(arguments: Happening.allCases)
    func `the second starts again once what changed is drawn`(_ happening: Happening) async throws {
        let bench = try Self.standing()
        bench.drawingTakes = 700_000
        try happening.happen(on: bench)
        bench.endTurn()
        try await Self.countsFromASecondOn(bench, happening.holdsBack)
    }

    /// The main thread is busy with what follows the change for two seconds: the person sees the prompt as it was.
    @Test(arguments: Happening.allCases)
    func `nothing it holds back counts before what changed is drawn`(_ happening: Happening) async throws {
        let bench = try Self.standing()
        try happening.happen(on: bench)
        bench.stall(microseconds: 2 * Self.second)
        #expect(try await Self.allowsNow(bench) == false)
        #expect(Self.pausesNow(bench) == (happening.holdsBack == .whatAllows))
    }

    /// What an earlier answer came to is read before the next one, as it comes and as it goes.
    @Test func `the line about the last answer is drawn before the second starts, and so is its going`() async throws {
        let bench = try Self.standing()
        bench.mustSendAgain = true
        try bench.press(.allowForSession)
        await bench.answered()
        #expect(bench.state?.lines.map(\.spoken) == [HoldNotice.sessionNotUndone.sentence.text])
        bench.stall(microseconds: 2 * Self.second)
        #expect(try await Self.allowsNow(bench) == false)
        #expect(Self.pausesNow(bench))
        bench.pass(seconds: 2)

        bench.feed.changeUndone()
        #expect(bench.state?.lines.map(\.spoken) == [HoldNotice.changeRefused.sentence.text])
        bench.stall(microseconds: 2 * Self.second)
        #expect(try await Self.allowsNow(bench) == false)
        #expect(Self.pausesNow(bench))
        bench.endTurn()
        try await Self.countsFromASecondOn(bench, .whatAllows)
    }

    // MARK: Handled late

    /// Pressed a tenth of a second after the prompt was drawn, on what may have been meant for something else, and
    /// handled when a second has passed.
    @Test(arguments: [0, 1, 100_000, 999_999])
    func `a press made in the first second counts for nothing, however late it is handled`(
        _ moment: Int64
    ) async throws {
        for handled in [Self.second, 5 * Self.second, 20 * Self.second] {
            let bench = FeedBench()
            try bench.hold()
            bench.pass(microseconds: handled)
            bench.pressAge = handled - moment
            #expect(try await Self.allowsNow(bench) == false)
            #expect(!Self.pausesNow(bench))
            #expect(try await bench.counts(.keepStopped) == false)
            // The same press, made a second after the drawing.
            bench.pressAge = handled - Self.second
            #expect(try await Self.allowsNow(bench))
        }
    }

    @Test(arguments: Happening.allCases)
    func `a press made before what changed had stood a second is judged by that`(_ happening: Happening) async throws {
        let bench = try Self.standing()
        try happening.happen(on: bench)
        bench.pass(microseconds: 3 * Self.second)
        for age in [3 * Self.second + 50000, 3 * Self.second - 50000, 2 * Self.second + 1] {
            bench.pressAge = age
            #expect(try await Self.allowsNow(bench) == false, "made \(age) ago")
            #expect(Self.pausesNow(bench) == (happening.holdsBack == .whatAllows), "made \(age) ago")
        }
        bench.pressAge = 2 * Self.second
        #expect(Self.pausesNow(bench))
        #expect(try await Self.allowsNow(bench))
    }

    /// No clock that disagrees with the feed's makes a press younger than it is handled.
    @Test func `a press that says it is still to come is judged as made now`() async throws {
        let bench = FeedBench()
        try bench.hold()
        bench.pass(microseconds: Self.second - 1)
        for age in [-1, -Self.second, -100 * Self.second, .min] {
            bench.pressAge = age
            #expect(try await Self.allowsNow(bench) == false)
        }
        bench.pressAge = .max
        bench.pass()
        #expect(try await Self.allowsNow(bench) == false)
        bench.pressAge = 0
        #expect(try await Self.allowsNow(bench))
    }

    /// The deadline is the one thing judged by when a press is handled: a hold that is over is answered by nobody.
    @Test func `a press made in time and handled at the deadline counts for nothing`() async throws {
        let bench = FeedBench()
        try bench.hold()
        bench.wait(microseconds: 30 * Self.second)
        bench.pressAge = 10 * Self.second
        #expect(try await Self.allowsNow(bench) == false)
    }
}

// MARK: - What starts the second again

extension HoldPromptFeedSecondTests {
    /// What waits for a second, and what counts at once.
    enum HeldBack: Sendable {
        case everything
        case whatAllows
    }

    /// Whatever starts the second again on a prompt that has stood.
    enum Happening: CaseIterable, Sendable {
        case joined, reworded, moved, displaysChanged, uncovered, woke, stepOpenedAndClosed

        var holdsBack: HeldBack {
            self == .stepOpenedAndClosed ? .everything : .whatAllows
        }

        @MainActor
        func happen(on bench: FeedBench) throws {
            switch self {
            case .joined:
                try bench.hold()
            case .reworded:
                bench.hasSinceExited = true
                bench.feed.factsChanged()
            case .moved:
                bench.feed.windowStands(at: FeedBench.frame.offsetBy(dx: 0, dy: -40))
            case .displaysChanged:
                bench.feed.displaysChanged(windowAt: FeedBench.frame)
            case .uncovered:
                bench.feed.windowIsSeen(false)
                bench.feed.windowIsSeen(true)
            case .woke:
                bench.feed.visibilityChanged(MeterVisibility(screensAreAwake: false))
                bench.feed.visibilityChanged(MeterVisibility())
            case .stepOpenedAndClosed:
                try bench.setAddingToScope(true)
                try bench.setAddingToScope(false)
            }
        }
    }

    /// A prompt that has stood for three seconds, whose second each happening then starts again.
    private static func standing() throws -> FeedBench {
        let bench = FeedBench()
        try bench.hold()
        bench.pass(seconds: 3)
        return bench
    }

    /// Nothing that waits counts until the last microsecond of the second from now, and then it does.
    private static func countsFromASecondOn(_ bench: FeedBench, _ heldBack: HeldBack) async throws {
        bench.wait(microseconds: second - 1)
        #expect(try await allowsNow(bench) == false)
        #expect(pausesNow(bench) == (heldBack == .whatAllows))
        bench.wait(microseconds: 1)
        #expect(pausesNow(bench))
        #expect(try await allowsNow(bench))
    }

    private static func allowsNow(_ bench: FeedBench) async throws -> Bool {
        try await bench.allowOnceCounts()
    }

    /// Whether a press on the pause counts now. It stands for everything that only stops: it waits as Keep stopped
    /// does, by one and the same rule (`HoldPanelGuardTests`), and here it changes nothing, so it can be tried again.
    private static func pausesNow(_ bench: FeedBench) -> Bool {
        guard let prompt = bench.prompt else { return false }
        let before = bench.paused.count
        bench.pauseEndsHolds = false
        bench.feed.actions.pause(prompt.id)
        return bench.paused.count > before
    }
}
