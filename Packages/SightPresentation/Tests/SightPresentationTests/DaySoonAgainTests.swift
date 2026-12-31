// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import Testing

/// A page of who runs that is read again soon, while an agent that runs may not be on it yet and nothing would tell of
/// it (views.md §14.5): how long it waits, when it stops, and that the list, Glance and the Now page each do so.
@Suite(.hangCeiling)
@MainActor
struct DaySoonAgainTests {
    typealias Clock = ActivityFeedTests.Clock

    @Test func `it waits a second, twice as long each time after that, and a minute at most`() {
        let pauses = (0 ... 9).map(DaySoonAgain.pause(after:))
        #expect(pauses == [1, 2, 4, 8, 16, 32, 60, 60, 60, 60].map(Duration.seconds))
        #expect(DaySoonAgain.pause(after: -1) == .seconds(1) && DaySoonAgain.pause(after: .max) == .seconds(60))
    }

    /// Once it is no longer so, the next time begins at a second again.
    @Test func `it asks while it is so, and not once it is over`() async {
        let pauses = Pauses()
        let soon = DaySoonAgain(wait: Pauses.given(pauses))
        var asked = 0
        for times in 1 ... 3 {
            soon.shown(mayChangeSoon: true) { asked += 1 }
            await pauses.waitUntilAsked(times)
            #expect(asked == times - 1)
            await pauses.endLast()
            await soon.waiting?.value
            #expect(asked == times)
        }
        soon.shown(mayChangeSoon: false) { asked += 1 }
        #expect(soon.waiting == nil)
        soon.shown(mayChangeSoon: true) { asked += 1 }
        await pauses.waitUntilAsked(4)
        #expect(await pauses.asked == [1, 2, 4, 1].map(Duration.seconds) && asked == 3)
        soon.stop()
    }

    /// A page that is read for another reason meanwhile, as for new data, waits no longer the next time.
    @Test func `stopped, or shown again before the wait is over, the wait before asks for nothing`() async {
        let pauses = Pauses()
        let soon = DaySoonAgain(wait: Pauses.given(pauses))
        var asked: [String] = []
        soon.shown(mayChangeSoon: true) { asked.append("first") }
        let first = soon.waiting
        await pauses.waitUntilAsked(1)
        soon.shown(mayChangeSoon: true) { asked.append("second") }
        await first?.value
        let second = soon.waiting
        await pauses.waitUntilAsked(2)
        soon.stop()
        #expect(soon.waiting == nil)
        await second?.value
        #expect(asked.isEmpty)
        #expect(await pauses.asked == [.seconds(1), .seconds(1)])
    }

    // MARK: - The three pages

    /// A source that gives each of these in turn, and the last from then on.
    private actor InTurn {
        private var readings: [AgentsReading]
        private(set) var asked = 0

        init(_ readings: [AgentsReading]) {
            self.readings = readings
        }

        func next() -> AgentsReading? {
            asked += 1
            return readings.count > 1 ? readings.removeFirst() : readings.first
        }
    }

    /// The sample day as Sight finds who runs on it: still looking, then one more that has no row yet, then all.
    private static func inTurn() throws -> InTurn {
        let day = try GivenDay.sample()
        let days = [
            day.knowing(lessTheLast: 1, firstPassEnded: false), day.knowing(lessTheLast: 1, notStored: 1), day,
        ]
        return InTurn(days.map(\.reading))
    }

    private static let looking = "Sight is still looking, so there may be more."
    private static let notListed = "1 more is running that isn't listed yet."

    /// Told of new data it has no minute of its own, so nothing but this reads it again.
    @Test func `the list finds the agent that had no row yet`() async throws {
        let (source, pauses) = try (Self.inTurn(), Pauses())
        let feed = AgentsDay.feed(refresh: .whenTold, pauses: pauses) { _ in await source.next() }
        feed.setShown(true)
        await feed.settle()
        #expect(try AgentsDay.list(feed.page).notice == Self.looking)
        for (times, notice) in [(1, Self.notListed), (2, nil)] {
            await pauses.waitUntilAsked(times)
            let waiting = feed.waitingForSoon
            await pauses.endLast()
            await waiting?.value
            await feed.settle()
            #expect(try AgentsDay.list(feed.page).notice == notice)
        }
        #expect(feed.waitingForSoon == nil && feed.started == 3)
        #expect(await pauses.asked == [.seconds(1), .seconds(2)])
        #expect(try AgentsDay.list(feed.page).agents.count + AgentsDay.list(feed.page).bots.count == 4)
    }

    @Test func `so does Glance, and out of sight or closed it waits for nothing`() async throws {
        let (source, pauses) = try (Self.inTurn(), Pauses())
        let feed = GlanceActorsFeedTests.feed(refresh: .whenTold, pauses: pauses) { _ in await source.next() }
        feed.show(.connected)
        await feed.settle()
        #expect(try GlanceDay.list(feed.actors).notice == Self.looking)
        await pauses.waitUntilAsked(1)
        let waiting = feed.reads.soon.waiting
        feed.hide()
        await waiting?.value
        #expect(feed.reads.soon.waiting == nil && feed.reads.started == 1)
        feed.show(.connected)
        await feed.settle()
        #expect(try GlanceDay.list(feed.actors).notice == Self.notListed, "read as it is back, within the minute")
        await pauses.waitUntilAsked(2)
        #expect(await pauses.asked == [.seconds(1), .seconds(1)])
        feed.close()
        #expect(feed.reads.soon.waiting == nil)
    }

    @Test func `the Now page does`() async throws {
        let (source, pauses, whole) = try (Self.inTurn(), Pauses(), NowStage.sample())
        let stage = NowStage(refresh: .whenTold, pauses: pauses, source: {
            NowFeed.Source(
                AgentsSource(browsers: .sampleDay) { _ in await source.next() }, activity: whole.activity,
                sinceLook: whole.sinceLook,
                context: whole.context
            )
        })
        await stage.show()
        stage.feed.dayHasNewData()
        await stage.settle()
        #expect(try stage.day().notice == Self.looking)
        for (times, notice) in [(1, Self.notListed), (2, nil)] {
            await pauses.waitUntilAsked(times)
            let waiting = stage.feed.reads.soon.waiting
            await pauses.endLast()
            await waiting?.value
            await stage.settle()
            #expect(try stage.day().notice == notice)
        }
        #expect(stage.feed.reads.soon.waiting == nil && stage.feed.reads.started == 3)
        stage.feed.close()
    }
}
