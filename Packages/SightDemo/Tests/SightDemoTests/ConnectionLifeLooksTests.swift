// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightNet
import Testing

/// What a provider that looks every five seconds tells of one sample connection.
struct ConnectionLifeLooksTests {
    /// A connection by its first and last moments, in seconds from the day's start, and the looks that find it.
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let first: Int
        let end: Int?
        let found: [Int]
        let gone: Int?
    }

    /// The last look is at 100 seconds, and the scenario's "now" two seconds after it.
    static let cases = [
        Case(testDescription: "made at a look, over at a look", first: 10, end: 20, found: [10, 15], gone: 20),
        Case(testDescription: "made and over between looks", first: 11, end: 19, found: [15], gone: 20),
        Case(testDescription: "over within a second of a look", first: 10, end: 11, found: [10], gone: 15),
        Case(testDescription: "came and went between two looks", first: 11, end: 14, found: [], gone: nil),
        Case(testDescription: "over at the first look after it", first: 11, end: 15, found: [], gone: nil),
        Case(testDescription: "still open", first: 88, end: nil, found: [90, 95, 100], gone: nil),
        Case(testDescription: "open since the last look", first: 101, end: nil, found: [], gone: nil),
        Case(testDescription: "over since the last look", first: 94, end: 101, found: [95, 100], gone: nil),
        Case(testDescription: "over long after now", first: 94, end: 190, found: [95, 100], gone: nil),
    ]

    static func date(_ second: Int) -> Date {
        Day.scenario.dayStart.addingTimeInterval(TimeInterval(second))
    }

    @Test(arguments: cases)
    func `it is told of at each look that finds it, and once more when it is gone`(_ row: Case) {
        var final = ConnectionLifeTests.ended
        (final.firstSeen, final.lastSeen) = (Self.date(row.first), Self.date(row.end ?? 102))
        final.end = row.end.map { ConnectionEnd(time: Self.date($0), isExact: true) }
        let life = ConnectionLife(final: final, reported: final.firstSeen)

        let told = life.sightings(from: Day.scenario.dayStart, every: 5, until: Self.date(102))
        #expect(told.map(\.time) == (row.found + [row.gone].compactMap(\.self)).map(Self.date))
        for (index, change) in told.enumerated() {
            guard let record = change.event.record else {
                Issue.record("Not a record: \(change.event)")
                continue
            }
            let isGone = row.gone.map(Self.date) == change.time
            #expect(record.id == final.id && record.remote == final.remote && record.process == final.process)
            #expect(record.firstSeen == row.found.first.map(Self.date) && !record.firstSeenIsStart)
            #expect(record.lastSeen == (isGone ? row.found.last.map(Self.date) : change.time))
            #expect(record.end == (isGone ? ConnectionEnd(time: change.time, isExact: false) : nil))
            #expect(record.hostName == .unknown(.notCovered) && record.bytes == .unknown(.notCovered))
            let expected: ConnectionEvent = isGone ? .ended(record) : index == 0 ? .appeared(record) : .updated(record)
            #expect(change.event == expected)
        }
    }
}
