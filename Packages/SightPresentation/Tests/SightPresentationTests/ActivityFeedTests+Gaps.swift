// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// A gap whose reason is not known, on its way from the feed's inputs to the timeline's line (views.md §13.8).
extension ActivityFeedTests {
    /// Every reason a gap can have, known or not, as the lines of gaps with the same two times stand: by their words,
    /// and by the reason where those are alike. Three are "Sight wasn't looking", and five "Sight may have missed".
    static let reasonsInOrder: [Observed<GapReason>] = [
        .known(.notRunning), .unknown(.notReported), .unknown(.notCovered), .known(.notLooking),
        .known(.watchLimited), .known(.subscriberFellBehind), .known(.sourceFailed), .known(.lookLimited),
        .known(.fellBehind), .known(.switchedOff),
    ]

    /// A feed over gaps of the sample day's 3:25 to 7:41, one for each reason.
    static func feed(_ reasons: [Observed<GapReason>]) throws -> ActivityFeed {
        let day = formatter.calendar.startOfDay(for: scenario.now)
        let gaps = try reasons.map { reason in
            try #require(StreamGap(
                stream: .connections, from: day.addingTimeInterval(205 * 60), to: day.addingTimeInterval(461 * 60),
                reason: reason
            ))
        }
        let feed = ActivityFeed.of(source(gaps), now: { scenario.now })
        feed.setShown(true)
        return feed
    }

    @Test func `a gap whose reason is not known has its line, which claims no reason`() async throws {
        let feed = try Self.feed([.unknown(.notReported)])
        await feed.settle()
        let line = try #require(Self.gaps(feed).first)
        #expect(line.reason == .unknown(.notReported))
        #expect(line.text == "Sight wasn't looking from 3:25\u{202F}AM to 7:41\u{202F}AM.")
    }

    /// The looks went on through it, so it has no line among the others, and none in the table at 4×, where a gap of
    /// any length has one. The page says it over them.
    @Test(arguments: [GapReason.watchLimited, .lookLimited], [Depth.glance, .detail])
    func `when Sight was at one of its limits is said over the lines, and in none`(
        reason: GapReason, depth: Depth
    ) async throws {
        let day = Self.formatter.calendar.startOfDay(for: Self.scenario.now)
        let gap = try #require(StreamGap(
            stream: .processes, from: day.addingTimeInterval(205 * 60), to: day.addingTimeInterval(461 * 60),
            reason: .known(reason)
        ))
        let feed = ActivityFeed.of(Self.source([gap]), now: { Self.scenario.now })
        feed.setDepth(depth)
        feed.setShown(true)
        await feed.settle()
        guard case let .timeline(timeline) = feed.page else {
            Issue.record("no timeline")
            return
        }
        #expect(timeline.gaps.isEmpty && timeline.mayHaveMissed)
        #expect(timeline.notes == ["Sight may have missed connections from 3:25\u{202F}AM to 7:41\u{202F}AM."])
    }

    /// Whichever of two came first, and also where the words of both are the same: what tells such lines apart is
    /// their reason alone, so nobody would see why they changed places.
    @Test func `gaps at the same times stand in one order at every read, whatever their reasons`() async throws {
        let all = Self.reasonsInOrder
        #expect(all.count == GapReason.allCases.count + UnknownReason.allCases.count)
        let pairs = all.indices.flatMap { first in all[(first + 1)...].map { [all[first], $0] } }
        for reasons in pairs + [all] {
            for given in [reasons, reasons.reversed()] {
                let feed = try Self.feed(given)
                var orders: Set<[Observed<GapReason>]> = []
                for _ in 1 ... 20 {
                    feed.refresh()
                    await feed.settle()
                    orders.insert(Self.gaps(feed).map(\.reason))
                }
                #expect(orders == [reasons])
            }
        }
    }
}
