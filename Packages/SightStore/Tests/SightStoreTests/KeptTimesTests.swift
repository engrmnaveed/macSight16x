// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightStore
import Testing

/// How long the store keeps each thing. The times are `KeptRecord`'s, and written out in its own tests. What is held
/// here is that each thing the store deletes takes the right one: by its kind, since two kinds with one time could
/// otherwise be exchanged unseen, and a later change of the one would move the other.
struct KeptTimesTests {
    static let kinds: [FlowRetention.Expiring: (kind: KeptRecord, seconds: Double)] = [
        .connections: (.connections, 2_592_000), // 30 days
        .sessionDetails: (.sessionDetails, 2_592_000),
        .minutes: (.connectionMinutes, 2_678_400), // 31 days
        .sessionPaths: (.sessionPrograms, 2_678_400),
        .hours: (.connectionHours, 31_536_000), // 365 days
        .coverage: (.coverage, 31_536_000),
        .gaps: (.coverage, 31_536_000),
    ]

    @Test(arguments: FlowRetention.Expiring.allCases)
    func `each thing that goes by its age is kept as its own kind is`(thing: FlowRetention.Expiring) throws {
        let expected = try #require(Self.kinds[thing])
        #expect(thing.record == expected.kind)
        #expect(thing.kept == expected.seconds)
    }

    @Test func `so are the roll-ups`() {
        #expect(RollUpTier.minute.record == .connectionMinutes)
        #expect(RollUpTier.minute.kept == 2_678_400)
        #expect(RollUpTier.hour.record == .connectionHours)
        #expect(RollUpTier.hour.kept == 31_536_000)
    }

    @Test func `so are the contacts, the sessions and the runs`() {
        #expect(FlowRetention.contactRecord == .contacts)
        #expect(FlowRetention.contactsKept == 2_592_000)
        #expect(FlowRetention.sessionRecord == .sessions)
        #expect(FlowRetention.sessionsKept == 31_536_000)
    }

    /// The hours that name a session keep it for as long as they are kept themselves. Were the two times ever not one,
    /// what a person is told of the sessions would no longer be so.
    @Test func `a session is kept as long as the hours that name it`() {
        #expect(KeptRecord.sessions.time == KeptRecord.connectionHours.time)
    }

    @Test func `so are the vitals`() {
        #expect(StoreRetention.minuteRecord == .vitalsMinutes)
        #expect(StoreRetention.standard.minutes == .seconds(172_800)) // 48 hours
        #expect(StoreRetention.quarterHourRecord == .vitalsQuarterHours)
        #expect(StoreRetention.standard.quarterHours == .seconds(2_678_400)) // 31 days
        #expect(StoreRetention.hourRecord == .vitalsHours)
        #expect(StoreRetention.standard.hours == .seconds(31_536_000)) // 365 days
    }
}
