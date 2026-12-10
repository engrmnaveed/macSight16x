// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals
import Testing

struct RecordedHistoryTests {
    static let start = Date(timeIntervalSince1970: 1_796_342_400)

    static let history = RecordedHistory(
        metric: MetricID("network.received", instance: .named(ObservedString("made-up \"if\"; DROP"))),
        resolution: .minute,
        buckets: [
            HistoryBucket(
                start: start,
                content: .summary(BucketSummary(average: 1.5, minimum: 1, maximum: 2, last: 2, coverage: 0.5))
            ),
            HistoryBucket(start: start.addingTimeInterval(60), content: .noReadDue),
            HistoryBucket(start: start.addingTimeInterval(120), content: .unknown(.notReported)),
        ],
        gaps: [ObservationGap(from: start, to: start.addingTimeInterval(5), reason: .sourceFailed)!],
        recordedThrough: start.addingTimeInterval(180)
    )

    @Test func `a recorded history survives JSON and property list coding`() throws {
        let json = try JSONDecoder().decode(RecordedHistory.self, from: JSONEncoder().encode(Self.history))
        #expect(json == Self.history)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let list = try PropertyListDecoder().decode([RecordedHistory].self, from: encoder.encode([Self.history]))
        #expect(list == [Self.history])
    }

    @Test func `only a bucket with a known reading has a summary`() {
        #expect(Self.history.buckets.map { $0.summary != nil } == [true, false, false])
    }

    @Test func `the three kinds of bucket are told apart`() {
        #expect(HistoryBucket.Content.noReadDue != .unknown(.notReported))
        #expect(HistoryBucket.Content.unknown(.notReported) != .unknown(.notCovered))
    }
}
