// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// Content that is made again as time goes on. The clock and the waiting are the test's own, so nothing here takes
/// longer on a busy machine, or passes because of one. The limit is for content that never keeps the time, and as long
/// as `NetworkPageRefreshTests` has it, for the same reason.
@Suite(.timeLimit(.minutes(60)))
@MainActor
struct TimedContentTests {
    /// Ten seconds into a minute.
    private static let start = Date(timeIntervalSinceReferenceDate: 60000 + 10)

    /// A clock that a wait moves on, as many times as the test allows. The next wait goes on until it is cancelled, or
    /// until the test ends it, which moves nothing.
    @MainActor private final class Clock {
        var now = TimedContentTests.start
        var waits: [TimeInterval] = []
        private var left: Int
        private var lastWait: AsyncStream<Void>.Continuation?

        init(ticks: Int) {
            left = ticks
        }

        func wait(_ interval: TimeInterval) async {
            waits.append(interval)
            guard left > 0 else {
                let (end, continuation) = AsyncStream<Void>.makeStream()
                lastWait = continuation
                for await _ in end {}
                return
            }
            left -= 1
            now += interval
        }

        func endLastWait() {
            lastWait?.finish()
        }

        /// Returns once content has begun as many waits, or the test was cancelled by its limit.
        func begins(waits count: Int) async {
            while waits.count < count, !Task.isCancelled {
                await Task.yield()
            }
        }
    }

    /// Content that says how many seconds after the start it was made for.
    private func content(_ clock: Clock, againAt moment: Date?) -> some View {
        var content = TimedContent(againAt: moment, now: { clock.now }, content: { time in
            Text(verbatim: "\(time.timeIntervalSince(Self.start))")
        })
        content.wait = clock.wait
        return content
    }

    /// Hosts that content, and gives what it says in the end.
    private func said(ticks: Int, againAt moment: Date?) async -> (words: [String], waits: [TimeInterval]) {
        let clock = Clock(ticks: ticks)
        let tree = AccessibilityTree(content(clock, againAt: moment))
        await clock.begins(waits: ticks + 1)
        tree.settle()
        return (tree.elements.map(\.words), clock.waits)
    }

    @Test(.readsAccessibilityTree) func `it is made again with each full minute`() async {
        let once = await said(ticks: 1, againAt: nil)
        #expect(once.words == ["AXStaticText | 50.0"])
        #expect(once.waits == [50, 60])
        let twice = await said(ticks: 2, againAt: nil)
        #expect(twice.words == ["AXStaticText | 110.0"])
    }

    @Test(.readsAccessibilityTree) func `it is made again at the moment it names, and then with the minutes`() async {
        let moment = Self.start.addingTimeInterval(0.5)
        let there = await said(ticks: 1, againAt: moment)
        #expect(there.words == ["AXStaticText | 0.5"])
        #expect(there.waits == [0.5, 49.5])
    }

    /// As when an offer comes while the update window is open: its button would else wait for the next full minute.
    /// Content that goes on with its first wait waits for the minute once more when that one ends.
    @Test(.readsAccessibilityTree) func `a moment that is named later takes the place of the minute`() async {
        let clock = Clock(ticks: 0)
        let tree = AccessibilityTree(content(clock, againAt: nil))
        await clock.begins(waits: 1)
        tree.show(content(clock, againAt: Self.start.addingTimeInterval(0.5)))
        clock.endLastWait()
        await clock.begins(waits: 2)
        #expect(clock.waits.prefix(2) == [50, 0.5])
    }

    @Test func `the next moment is a full minute, or the one that is named if it comes first`() {
        let minute = Self.start.addingTimeInterval(50)
        for (named, next) in [
            (nil, 50.0), (-1.0, 50.0), (0.0, 50.0), (0.5, 0.5), (50.0, 50.0), (51.0, 50.0),
        ] as [(Double?, Double)] {
            #expect(TimedMoments.next(after: Self.start, or: named.map(Self.start.addingTimeInterval))
                == Self.start.addingTimeInterval(next))
        }
        // On a full minute it is the one after it.
        #expect(TimedMoments.next(after: minute, or: nil) == minute.addingTimeInterval(60))
    }
}
