// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightVitals
import Testing

struct HistoryResolutionTests {
    /// 2026-12-04 00:00:00 UTC, a whole day, hour and minute.
    static let midnight = Date(timeIntervalSince1970: 1_796_342_400)

    static func at(_ seconds: Double) -> Date {
        midnight.addingTimeInterval(seconds)
    }

    @Test(arguments: [
        (HistoryResolution.minute, 60.0, 59.999, 0.0),
        (.minute, 60.0, 60, 60),
        (.quarterHour, 900.0, 1799, 900),
        (.hour, 3600.0, 7199.5, 3600),
        (.hour, 3600.0, -1, -3600),
    ])
    func `a date falls in the bucket that starts on the whole step before it`(
        resolution: HistoryResolution,
        length: Double,
        offset: Double,
        expected: Double
    ) {
        #expect(resolution.interval == length)
        #expect(resolution.bucketStart(containing: Self.at(offset)) == Self.at(expected))
    }

    @Test func `the buckets of a range run from its start's bucket to the one holding the instant before its end`() {
        let range = DateInterval(start: Self.at(30), end: Self.at(150))
        #expect(HistoryResolution.minute.bucketStarts(covering: range) == [Self.at(0), Self.at(60), Self.at(120)])
        let aligned = DateInterval(start: Self.at(0), end: Self.at(120))
        #expect(HistoryResolution.minute.bucketStarts(covering: aligned) == [Self.at(0), Self.at(60)])
        let empty = DateInterval(start: Self.at(60), duration: 0)
        #expect(HistoryResolution.minute.bucketStarts(covering: empty).isEmpty)
    }

    @Test func `the four chart ranges have the expected number of buckets`() {
        let end = Self.at(86400 * 40)
        func count(_ hours: Double, _ resolution: HistoryResolution) -> Int {
            resolution.bucketStarts(covering: DateInterval(start: end.addingTimeInterval(-hours * 3600), end: end))
                .count
        }
        #expect(count(1, .minute) == 60)
        #expect(count(24, .minute) == 1440)
        #expect(count(24 * 7, .quarterHour) == 672)
        #expect(count(24 * 30, .quarterHour) == 2880)
    }
}
