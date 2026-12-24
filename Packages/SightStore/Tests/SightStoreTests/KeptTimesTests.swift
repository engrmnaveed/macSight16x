// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightStore
import Testing

/// How long the store keeps each thing, with every number written out. The times are `KeptRecord`'s; what is held here
/// is that each thing the store deletes takes the right one.
struct KeptTimesTests {
    static let seconds: [FlowRetention.Expiring: Double] = [
        .connections: 2_592_000, // 30 days
        .sessionDetails: 2_592_000,
        .minutes: 2_678_400, // 31 days
        .sessionPaths: 2_678_400,
        .hours: 31_536_000, // 365 days
        .coverage: 31_536_000,
        .gaps: 31_536_000,
    ]

    @Test(arguments: FlowRetention.Expiring.allCases)
    func `each thing that goes by its age is kept for the time written here`(kind: FlowRetention.Expiring) throws {
        #expect(try kind.kept == #require(Self.seconds[kind]))
    }

    @Test func `the roll-ups and the contacts are kept for the times written here`() {
        #expect(RollUpTier.minute.kept == 2_678_400)
        #expect(RollUpTier.hour.kept == 31_536_000)
        #expect(FlowRetention.contactsKept == 2_592_000)
    }

    /// What a session is kept for is asked of the hours that name it, so the two are one time.
    @Test func `a session is kept as long as the hours that name it`() {
        #expect(KeptRecord.sessions.time == KeptRecord.connectionHours.time)
    }

    @Test func `the vitals are kept for the times written here`() {
        #expect(StoreRetention.standard.minutes == .seconds(172_800)) // 48 hours
        #expect(StoreRetention.standard.quarterHours == .seconds(2_678_400)) // 31 days
        #expect(StoreRetention.standard.hours == .seconds(31_536_000)) // 365 days
    }
}
