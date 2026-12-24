// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// A gap whose reason is not known, on its way from the feed's inputs to the timeline's line (views.md §13.8).
extension ActivityFeedTests {
    /// The lines of the feed over these gaps, of the sample day's 3:25 to 7:41, each with its reason.
    static func lines(_ reasons: [Observed<GapReason>]) async throws -> [ActivityGapLine] {
        let day = formatter.calendar.startOfDay(for: scenario.now)
        let gaps = try reasons.map { reason in
            try #require(StreamGap(
                stream: .connections, from: day.addingTimeInterval(205 * 60), to: day.addingTimeInterval(461 * 60),
                reason: reason
            ))
        }
        let feed = ActivityFeed(source: source(gaps), context: context, now: { scenario.now })
        feed.setShown(true)
        await feed.settle()
        return Self.gaps(feed)
    }

    @Test func `a gap whose reason is not known has its line, which claims no reason`() async throws {
        let line = try #require(try await Self.lines([.unknown(.notReported)]).first)
        #expect(line.reason == .unknown(.notReported))
        #expect(line.text == "Sight wasn't looking from 3:25\u{202F}AM to 7:41\u{202F}AM.")
    }

    /// The lines of gaps with the same two times stand in one order at every read, whatever order the gaps came in.
    @Test func `gaps at the same times for other reasons keep one order`() async throws {
        let reasons: [Observed<GapReason>] = [.known(.notRunning), .known(.switchedOff), .unknown(.notReported)]
        let texts = [
            "Sight wasn't running from 3:25\u{202F}AM to 7:41\u{202F}AM.",
            "Sight wasn't looking from 3:25\u{202F}AM to 7:41\u{202F}AM.",
            "Network visibility was off from 3:25\u{202F}AM to 7:41\u{202F}AM.",
        ]
        #expect(try await Self.lines(reasons).map(\.text) == texts)
        #expect(try await Self.lines(reasons.reversed()).map(\.text) == texts)
    }
}
