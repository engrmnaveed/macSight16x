// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the day's sentences say while the connections were read less far than now: never "Nothing yet.", never a whole
/// count, and through when they were read (hard rule 12).
struct LedgerSummaryReadThroughTests {
    /// 10:02, when the pages of these tests are read, in seconds from midnight.
    static let now = 36120.0
    static let eight = 28800.0

    static let nothingSeen = "Sight has seen nothing go online today."
    static let throughEight = "Sight has read connections only through 8:00\u{202F}AM, so any made since then may not "
        + "be counted."
    static let notRead = "Sight hasn't read the latest connections, so some may not be counted."

    /// The summary at `now` of a day read `through` a moment, or never read.
    static func summary(
        _ records: [Record] = [],
        and others: [BurstGrouper.Input] = [],
        through: Double?,
        start: Double = 0,
        source: Coverage? = .exact
    ) throws -> LedgerSummary {
        let marks = through.map { [Marks.watermark($0)] } ?? []
        let day = try Ledgers.day(of: records, and: others + marks, start: start, at: now)
        return try #require(LedgerSummary(
            day, source: source, beganAtErase: start > 0, context: LedgerWords.context
        ))
    }

    static func service(at time: Double) throws -> Record {
        try Record(LedgerWords.claudeCode(), Places.service("svc-a")).with {
            ($0.firstSeen, $0.end) = (time, time + 1)
        }
    }

    @Test func `an empty day read less far than now is never Nothing yet`() throws {
        let early = try Self.summary(through: 60)
        #expect(early.headline?.text == Self.nothingSeen && early.closing == nil)
        #expect(early.notes.map(\.text) == [
            "Sight has read connections only through 12:01\u{202F}AM, so any made since then may not be counted.",
        ])
        let never = try Self.summary(through: nil)
        #expect(never.headline?.text == Self.nothingSeen && never.closing == nil)
        #expect(never.notes.map(\.text) == [Self.notRead])
    }

    @Test func `a day with one place read less far than now is not said to be all so far`() throws {
        let summary = try Self.summary([Self.service(at: 600)], through: Self.eight)
        #expect(summary.headline?.text == "Sight saw this Mac talk to 1 service today.")
        #expect(summary.notes.map(\.text) == [Self.throughEight] && summary.closing == nil)
        let stopped = try LedgerSummaryTests.stopped(LedgerWords.address(42))
        #expect(try Self.summary([stopped], through: Self.eight).stopped?.text
            == "At least 1 address Sight doesn't recognize was stopped.")
    }

    /// The pages read about once a minute, and so does a quiet store write how far it read: nothing is wrong when a day
    /// was read a little more than a minute less far, and no line comes and goes because of it.
    @Test func `read up to two minutes ago, a day is whole`() throws {
        for through in [Self.now, Self.now - 65, Self.now - 120] {
            let empty = try Self.summary(through: through)
            #expect(empty.headline?.text == "Nothing yet." && empty.notes.isEmpty && empty.closing != nil)
            let one = try Self.summary([Self.service(at: 600)], through: through)
            #expect(one.headline?.text == "This Mac has talked to 1 service so far." && one.notes.isEmpty)
        }
        #expect(try Self.summary(through: Self.now - 121).headline?.text == Self.nothingSeen)
    }

    /// Of a time before the day the page says nothing, also not that it was read then.
    @Test func `read through a time before the day began, it says only that the latest were not read`() throws {
        let erased = 32400.0
        for through in [erased - 7200, erased, nil] {
            let summary = try Self.summary(through: through, start: erased)
            #expect(summary.headline?.text == "Sight has seen nothing go online since 9:00\u{202F}AM.")
            #expect(summary.notes.map(\.text) == [
                "You erased the activity at 9:00\u{202F}AM, so nothing from before then is here.", Self.notRead,
            ])
        }
    }

    @Test func `the line comes after the times that are over, and before what goes on`() throws {
        let gap = try LedgerWords.gap(3600, 7200)
        let looks = try BurstGrouper.Input.lookedOnly(Marks.looks(Self.eight - 60, nil))
        let summary = try Self.summary([Self.service(at: 600)], and: [gap, looks], through: Self.eight)
        #expect(summary.notes.map(\.text) == [
            "Sight wasn't running from 1:00\u{202F}AM to 2:00\u{202F}AM, so any connections made then may not be "
                + "counted.",
            Self.throughEight,
            "Sight looks every 5 seconds, so short connections can be missed.",
        ])
        // With more times than get a line each, it keeps its own: it is not over.
        let gaps = try (1 ... 4).map { try LedgerWords.gap(Double($0) * 3600, Double($0) * 3600 + 600) }
        #expect(try Self.summary([Self.service(at: 600)], and: gaps, through: Self.eight).notes.map(\.text) == [
            "Sight may have missed connections 4 times on this day.", Self.throughEight,
        ])
    }

    /// What is stored and could not be read is in no input, so whoever keeps the ledger says it. Every figure is then
    /// what Sight saw, or the least there may have been.
    @Test func `a day of which some could not be read is never said as a whole one`() throws {
        let line = "Some of what Sight stored today couldn't be read, so there may have been more connections than "
            + "it shows."
        func summary(_ records: [Record]) throws -> LedgerSummary {
            var ledger = DestinationLedger(start: Clock.at(0))
            ledger.hasUnreadable = true
            try ledger.apply(records.map { try $0.input } + [Marks.watermark(Self.now)])
            let day = ledger.day(at: Clock.at(Self.now))
            #expect(day.coverage.mayHaveMissed && !day.coverage.countsEveryConnection)
            return try #require(LedgerSummary(
                day, source: .exact, beganAtErase: false, context: LedgerWords.context
            ))
        }
        let empty = try summary([])
        #expect(empty.headline?.text == Self.nothingSeen && empty.closing == nil)
        #expect(empty.notes.map(\.text) == [line])
        let one = try summary([Self.service(at: 600)])
        #expect(one.headline?.text == "Sight saw this Mac talk to 1 service today." && one.closing == nil)
        #expect(one.notes.map(\.text) == [line])
        #expect(try summary([LedgerSummaryTests.stopped(LedgerWords.address(42))]).stopped?.text
            == "At least 1 address Sight doesn't recognize was stopped.")
    }

    /// With nothing that sees connections, the page says its state, and nothing of how far it was read.
    @Test func `an empty day with no source has no line of it`() throws {
        #expect(try Self.summary(through: nil, source: nil).notes.isEmpty)
    }
}
