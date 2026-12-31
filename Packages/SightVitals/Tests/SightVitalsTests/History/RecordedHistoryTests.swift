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
        gaps: [
            RecordedGap(from: start, to: start.addingTimeInterval(5), reason: .known(.sourceFailed))!,
            RecordedGap(from: start, to: start.addingTimeInterval(60), reason: .unknown(.notReported))!,
        ],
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

    @Test func `known reasons keep the original coding and unknown reasons may hide a reading`() throws {
        let known = Self.history.gaps[0]
        let original = try #require(ObservationGap(from: known.from, to: known.to, reason: .sourceFailed))
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        #expect(try decoder.decode(RecordedGap.self, from: encoder.encode(original)) == known)
        #expect(try decoder.decode(ObservationGap.self, from: encoder.encode(known)) == original)
        let future = Data(#"{"from":0,"to":1,"reason":"future"}"#.utf8)
        let gap = try decoder.decode(RecordedGap.self, from: future)
        #expect(gap.reason == .unknown(.notReported))
        #expect(gap.mayHaveMissed)
        let encoded = try #require(String(data: encoder.encode(gap), encoding: .utf8))
        #expect(!encoded.contains("future"))
    }

    @Test func `bad times cannot make a recorded gap even on decode`() {
        let end = Date(timeIntervalSince1970: .infinity)
        #expect(RecordedGap(from: Self.start, to: end, reason: .unknown(.notReported)) == nil)
        let reversed = Data(#"{"from":2,"to":1,"reason":"future"}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(RecordedGap.self, from: reversed) }
    }

    @Test func `only a bucket with a known reading has a summary`() {
        #expect(Self.history.buckets.map { $0.summary != nil } == [true, false, false])
    }

    @Test func `the three kinds of bucket are told apart`() {
        #expect(HistoryBucket.Content.noReadDue != .unknown(.notReported))
        #expect(HistoryBucket.Content.unknown(.notReported) != .unknown(.notCovered))
    }
}
