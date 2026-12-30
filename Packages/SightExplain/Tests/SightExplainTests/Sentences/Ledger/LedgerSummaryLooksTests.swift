// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the day's lines say of the stretches in which Sight learned of connections only at looks: when, for one that
/// is over, and that Sight looks at intervals, for one that goes on.
struct LedgerSummaryLooksTests {
    struct Stretch: Sendable {
        let from: Double
        let to: Double?
        let interval: Duration?

        init(_ from: Double, _ to: Double?, every interval: Duration? = .seconds(5)) {
            self.from = from
            self.to = to
            self.interval = interval
        }
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var looks: [Stretch] = []
        var gaps: [(from: Double, to: Double)] = []
        /// Whether one of the two connections was told of at a look, two seconds apart.
        var isSighted = false
        let notes: [String]
    }

    static let looks = "Sight looks every 5 seconds, so short connections can be missed."

    /// The day begins at midnight of `Clock.start`; the formatter writes a narrow space before the day period.
    static let cases = [
        Case(
            testDescription: "one that is over",
            looks: [Stretch(3600, 7200)],
            notes: ["Sight looked every 5 seconds from 1:00\u{202F}AM to 2:00\u{202F}AM, so short connections may have "
                + "been missed."]
        ),
        Case(
            testDescription: "one whose interval is not known",
            looks: [Stretch(3600, 7200, every: nil)],
            notes: ["Sight looked at intervals from 1:00\u{202F}AM to 2:00\u{202F}AM, so short connections may have "
                + "been missed."]
        ),
        Case(
            testDescription: "one from before the day began",
            looks: [Stretch(-90000, 7200)],
            notes: ["Sight looked every 5 seconds from 12:00\u{202F}AM to 2:00\u{202F}AM, so short connections may "
                + "have been missed."]
        ),
        Case(
            testDescription: "one over within a minute",
            looks: [Stretch(3601, 3620)],
            notes: ["Sight may have missed connections around 1:00\u{202F}AM."]
        ),
        Case(testDescription: "one that goes on", looks: [Stretch(3600, nil)], notes: [looks]),
        Case(
            testDescription: "one that goes on, at intervals not known",
            looks: [Stretch(3600, nil, every: nil)],
            notes: ["Sight looks at intervals, so short connections can be missed."]
        ),
        Case(
            testDescription: "one that is over and one that goes on, which looks less often",
            looks: [Stretch(3600, 7200, every: .seconds(10)), Stretch(9000, nil)],
            notes: [
                "Sight looked every 10 seconds from 1:00\u{202F}AM to 2:00\u{202F}AM, so short connections may have "
                    + "been missed.",
                looks,
            ]
        ),
        Case(
            testDescription: "one between two gaps, in the order of time",
            looks: [Stretch(7200, 9000)],
            gaps: [(3600, 7200), (9000, 10800)],
            notes: [
                "Sight wasn't running from 1:00\u{202F}AM to 2:00\u{202F}AM, so any connections made then may not be "
                    + "counted.",
                "Sight looked every 5 seconds from 2:00\u{202F}AM to 2:30\u{202F}AM, so short connections may have "
                    + "been missed.",
                "Sight wasn't running from 2:30\u{202F}AM to 3:00\u{202F}AM, so any connections made then may not be "
                    + "counted.",
            ]
        ),
        Case(
            testDescription: "more times than are listed, and one that goes on",
            looks: [Stretch(3600, 4000), Stretch(5000, 6000), Stretch(9000, nil)],
            gaps: [(4000, 4500), (6000, 7000)],
            notes: ["Sight may have missed connections 4 times on this day.", looks]
        ),
        Case(
            testDescription: "one that is over, with the connection seen in it",
            looks: [Stretch(10000, 12000)], isSighted: true,
            notes: ["Sight looked every 5 seconds from 2:46\u{202F}AM to 3:20\u{202F}AM, so short connections may have "
                + "been missed."]
        ),
        Case(
            testDescription: "none given, though a connection was seen at a look",
            isSighted: true,
            notes: ["Sight looks every 2 seconds, so short connections can be missed."]
        ),
    ]

    @Test(arguments: cases)
    func `the day says when Sight only looked`(_ row: Case) throws {
        var records = try LedgerSummaryTests.services(2).map { record in
            record.with { ($0.firstSeen, $0.end) = (11000, 11001) }
        }
        if row.isSighted {
            (records[0].coverage, records[0].interval) = (Record.coverage(existence: .sampled), .seconds(2))
        }
        let given = try row.looks.map { stretch in
            try BurstGrouper.Input.lookedOnly(Marks.looks(stretch.from, stretch.to, every: stretch.interval))
        } + row.gaps.map { try LedgerWords.gap($0.from, $0.to) }
        let summary = try LedgerWords.summary(records, and: given)
        #expect(summary.headline?.text == "Sight saw this Mac talk to 2 services today.")
        #expect(summary.notes.map(\.text) == row.notes)
    }

    /// The day says that nothing was seen, never that nothing happened, whatever the source tells of now.
    @Test func `an empty day after a stretch of looks says when that was`() throws {
        let morning = try BurstGrouper.Input.lookedOnly(Marks.looks(0, 7200))
        let summary = try LedgerWords.summary([], and: [morning], source: .exact)
        #expect(summary.headline?.text == "Sight has seen nothing go online today." && summary.closing == nil)
        #expect(summary.notes.map(\.text) == [
            "Sight looked every 5 seconds from 12:00\u{202F}AM to 2:00\u{202F}AM, so short connections may have been "
                + "missed.",
        ])
        let now = try LedgerWords.summary([], and: [.lookedOnly(Marks.looks(0, nil))], source: .sampled)
        #expect(now.notes.map(\.text) == [Self.looks])
    }

    /// Past the most the ledger lists, when Sight looked is not known, and neither is how many times.
    @Test func `stretches past those listed are said with no time and no number`() throws {
        let stretches = try [Marks.looks(3600, 7200), Marks.looks(9000, 9600)].map { BurstGrouper.Input.lookedOnly($0) }
        let summary = try LedgerWords.summary(
            LedgerSummaryTests.services(2), and: stretches, limits: Ledgers.limits(gaps: 1)
        )
        #expect(summary.notes.map(\.text) == ["Sight looks at intervals, so short connections can be missed."])
    }
}
