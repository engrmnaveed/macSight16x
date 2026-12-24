// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// Which card the page says will come, before the day is read: the one that comes (views.md §15.5, §15.9).
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct NetworkLoadingTests {
    /// The feed of a source that covers this much of the names, over a day of these connections.
    static func feed(names: Coverage?, _ inputs: [BurstGrouper.Input] = []) -> NetworkFeed {
        let given = LedgerInputs(book: NetworkDay.book(), mark: 1, inputs: inputs, coverage: .sampled)
        return NetworkDay.feed(names: names) { given.read(through: $1) }
    }

    @Test func `a source with no names has a day by program, and one that has not said has neither`() {
        for names in Coverage.allCases {
            let feed = Self.feed(names: names)
            #expect(feed.page == nil && feed.loading == (names == .unavailable ? .byProgram : .byPlace), "\(names)")
        }
        #expect(Self.feed(names: nil).loading == nil)
        #expect(NetworkFeed.unavailable().loading == nil)
    }

    /// The sample day as the app's demo mode gives it, from its first minute to its last: a page never stands in one
    /// card's columns and comes in the other's.
    @Test(arguments: DemoObserver.allCases)
    func `the sample day comes in the card whose columns stood in its place`(_ observer: DemoObserver) async throws {
        let network = try DemoNetwork(
            scenario: ActivityDemoTests.scenario, activity: ActivityDemoTests.activity(seenBy: observer)
        )
        let clock = ActivityFeedTests.Clock(NetworkDay.midnight)
        let feed = NetworkDay.feed(clock: clock, names: network.names) { network.inputs(after: $0, at: $1) }
        let card = try #require(feed.loading)
        #expect(feed.page == nil && card == (observer == .sampler ? .byProgram : .byPlace))
        var lists = 0
        for (hour, minute) in [(0, 0), (3, 0), (8, 38), (9, 26), (10, 2), (23, 59)] {
            clock.set(NetworkDay.at(hour, minute))
            feed.setShown(true)
            feed.refresh()
            await feed.settle()
            let page = try #require(feed.page)
            if case let .list(list) = page {
                #expect(list.card.kind == card, "at \(hour):\(minute)")
                lists += 1
            } else {
                #expect(throws: Never.self) { try NetworkDay.empty(page) }
            }
        }
        #expect(lists >= 3)
        // An erase, and midnight, bring the skeleton back.
        feed.dayBeganAgain()
        #expect(feed.page == nil && feed.loading == card)
    }

    /// Whatever such a day holds: nothing off this Mac, nothing kept, or another account's places alone.
    @Test func `a page told of no names never has a card by place`() async throws {
        let program = try NetworkProgramsTests.subject("program-a")
        let another = try NetworkProgramsTests.subject("program-b", account: .another)
        let port = try NetworkProgramsTests.connection(by: program, to: NetworkProgramsTests.port(5000))
        let browser = try NetworkProgramsTests.connection(by: program, to: .ofBrowser)
        let theirs = try NetworkProgramsTests.connection(by: another)
        for inputs in [[port], [browser], [theirs], [port, browser, theirs]] {
            let feed = Self.feed(names: .unavailable, inputs)
            #expect(feed.loading == .byProgram)
            feed.setShown(true)
            await feed.settle()
            #expect(try NetworkDay.list(feed.page).card.kind == .byProgram)
        }
    }
}
