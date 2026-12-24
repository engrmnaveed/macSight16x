// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// How long each kind of record is kept, with every number written out: a change of one deletes more, or less, on every
/// Mac that has Sight (security-privacy §4).
struct KeptRecordTests {
    static let seconds: [KeptRecord: Int64] = [
        .connections: 2_592_000, // 30 days
        .contacts: 2_592_000,
        .sessionDetails: 2_592_000,
        .connectionMinutes: 2_678_400, // 31 days
        .sessionPrograms: 2_678_400,
        .vitalsQuarterHours: 2_678_400,
        .connectionHours: 31_536_000, // 365 days
        .sessions: 31_536_000,
        .coverage: 31_536_000,
        .vitalsHours: 31_536_000,
        .vitalsMinutes: 172_800, // 48 hours
        .browsersPlaces: 600, // 10 minutes
    ]

    @Test(arguments: KeptRecord.allCases)
    func `each kind is kept for the time written here`(kind: KeptRecord) throws {
        #expect(try kind.time == .seconds(#require(Self.seconds[kind])))
    }
}
