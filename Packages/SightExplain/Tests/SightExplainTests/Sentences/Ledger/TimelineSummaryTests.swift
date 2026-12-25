// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the activity timeline says beside its lines: nothing of a day seen whole, and of any other never "Nothing yet."
/// or "That's everything so far today." (hard rule 12), as the Network section says it of the same day.
struct TimelineSummaryTests {
    /// 10:02, when the day of these tests is read, in seconds from midnight.
    static let now = 36120.0
    static let nothingSeen = "Sight has seen nothing go online today."
    static let looking = "Sight looks every 5 seconds, so short connections can be missed."
    static let noNames = LedgerSummarySampledTests.noNames
    static let unreadable = "Some of what Sight stored today couldn't be read, so there may have been more "
        + "connections than it shows."

    /// The day at `now` as the timeline says it: its connections counted for what their sources cover, and the ledger
    /// told of its gaps, its looks and how far it was read, and of no connection.
    static func summary(
        of inputs: [BurstGrouper.Input] = [],
        through: Double? = now,
        depth: Depth = .glance,
        source: Coverage? = .exact,
        erased: Double? = nil,
        hasUnreadable: Bool = false
    ) -> TimelineSummary {
        let marks = through.map { [Marks.watermark($0)] } ?? []
        var ledger = DestinationLedger(start: Clock.at(erased ?? 0))
        ledger.hasUnreadable = hasUnreadable
        ledger.apply(marks + inputs.filter { input in
            guard case .connection = input else { return true }
            return false
        })
        return TimelineSummary(
            ledger.day(at: Clock.at(now)),
            coverage: TimelineCoverageTests.coverage(inputs),
            bursts: BurstGrouper.group(inputs + marks),
            depth: depth,
            source: source,
            beganAtErase: erased != nil,
            context: LedgerWords.context
        )
    }

    static func agent() throws -> Subject {
        try TimelineCoverageTests.agent()
    }

    @Test(arguments: Depth.allCases)
    func `of a day seen whole it says nothing`(depth: Depth) throws {
        for inputs in try [[], [TimelineCoverageTests.counted(by: Self.agent())]] {
            let summary = Self.summary(of: inputs, depth: depth)
            #expect(summary.isWhole && summary.nothing == nil && summary.notes.isEmpty)
        }
    }

    /// A source that only looks tells of no connection that began and ended between two looks, so nothing is ever said
    /// to be everything: with no connection yet, with some of its own, and with those of a source that sees each.
    @Test func `a source that only looks has seen nothing, and says that it looks`() throws {
        let looks = try BurstGrouper.Input.lookedOnly(Marks.looks(0, nil))
        let empty = Self.summary(of: [looks], source: .sampled)
        #expect(!empty.isWhole && empty.nothing?.text == Self.nothingSeen)
        #expect(empty.notes.map(\.text) == [Self.looking])
        let agent = try Self.agent()
        let sampled = try TimelineCoverageTests.sampled(2, by: agent)
        let lines = Self.summary(of: [looks] + sampled, source: .sampled)
        #expect(!lines.isWhole && lines.notes.map(\.text) == [Self.looking, Self.noNames])
        // Where one that sees each took over, what the looks missed is still missing.
        let over = try Self.summary(of: [.lookedOnly(Marks.looks(0, 600)), TimelineCoverageTests.counted(by: agent)])
        #expect(!over.isWhole && over.notes.isEmpty)
    }

    /// The table has no such line yet (views.md §13.8), and never says that it has everything either.
    @Test func `past 1× the looks and the names are not spoken of`() throws {
        let day = try [.lookedOnly(Marks.looks(0, nil))] + TimelineCoverageTests.sampled(2, by: Self.agent())
        let summary = Self.summary(of: day, depth: .detail, source: .sampled, hasUnreadable: true)
        #expect(!summary.isWhole && summary.notes.map(\.text) == [Self.unreadable])
    }

    /// The gap has a line of its own in the timeline, so nothing over the lines says it again.
    @Test func `a day with a gap is not whole, and the gap is not said twice`() throws {
        let summary = try Self.summary(of: [LedgerWords.gap(3600, 7200)])
        #expect(!summary.isWhole && summary.notes.isEmpty)
    }

    @Test(arguments: [Depth.glance, .detail])
    func `a day read less far than now says through when`(depth: Depth) {
        let early = Self.summary(through: 28800, depth: depth)
        #expect(!early.isWhole && early.nothing?.text == Self.nothingSeen)
        #expect(early.notes.map(\.text) == [
            "Sight has read connections only through 8:00\u{202F}AM, so any made since then may not be counted.",
        ])
        let never = Self.summary(through: nil, depth: depth)
        #expect(!never.isWhole && never.notes.map(\.text) == [
            "Sight hasn't read the latest connections, so some may not be counted.",
        ])
    }

    @Test(arguments: [Depth.glance, .detail])
    func `a day of which some could not be read says so`(depth: Depth) {
        let summary = Self.summary(depth: depth, hasUnreadable: true)
        #expect(!summary.isWhole && summary.nothing?.text == Self.nothingSeen)
        #expect(summary.notes.map(\.text) == [Self.unreadable])
    }

    /// What was before the erase is theirs to erase: nothing says that it was missed, and nothing speaks of the whole
    /// day either.
    @Test func `a day that began at an erase says since when`() {
        let erased = "You erased the activity at 9:00\u{202F}AM, so nothing from before then is here."
        let whole = Self.summary(erased: 32400)
        #expect(!whole.isWhole && whole.nothing?.text == "Nothing since 9:00\u{202F}AM.")
        #expect(whole.notes.map(\.text) == [erased])
        let sampled = Self.summary(source: .sampled, erased: 32400)
        #expect(sampled.nothing?.text == "Sight has seen nothing go online since 9:00\u{202F}AM.")
        #expect(sampled.notes.map(\.text) == [
            erased, "Sight looks at intervals, so short connections can be missed.",
        ])
    }

    /// The order: what the person did, what is behind, what Sight misses, what could not be read, what has no name.
    @Test func `each has a line, in the order the Network section has them`() throws {
        let agent = try Self.agent()
        let after = try [UInt8(1), 2].map {
            try LedgerSummarySampledTests.record(agent, LedgerWords.address($0, .notCovered), at: 32410).input
        }
        let summary = try Self.summary(
            of: [.lookedOnly(Marks.looks(32400, nil))] + after, through: 32460, source: .sampled, erased: 32400,
            hasUnreadable: true
        )
        #expect(summary.notes.map(\.text) == [
            "You erased the activity at 9:00\u{202F}AM, so nothing from before then is here.",
            "Sight has read connections only through 9:01\u{202F}AM, so any made since then may not be counted.",
            Self.looking,
            Self.unreadable,
            Self.noNames,
        ])
    }

    /// The two pages speak of one day: where one says "Nothing yet." the other does, in the same words where neither
    /// can.
    @Test func `it says of an empty day what the Network section says`() throws {
        let days: [[BurstGrouper.Input]] = try [
            [], [LedgerWords.gap(3600, 7200)], [.lookedOnly(Marks.looks(0, nil))], [.lookedOnly(Marks.looks(0, 600))],
        ]
        for (place, inputs) in days.enumerated() {
            for source in [Coverage.exact, .sampled] {
                for erased in [nil, 1800.0] {
                    let timeline = Self.summary(of: inputs, source: source, erased: erased)
                    let day = Ledgers.day(inputs + [Marks.watermark(Self.now)], start: erased ?? 0, at: Self.now)
                    let network = try #require(LedgerSummary(
                        day, source: source, beganAtErase: erased != nil, context: LedgerWords.context
                    ))
                    #expect(network.headline?.text == timeline.nothing?.text ?? "Nothing yet.")
                    #expect(timeline.isWhole == (network.headline?.text == "Nothing yet."))
                    // The timeline has a line for each gap, and says of a stretch of looks that is over nothing but
                    // that it may have missed something. Every other note is the same.
                    let said = timeline.notes.map(\.text)
                    #expect(said == network.notes.map(\.text).filter(said.contains), "day \(place)")
                    let hasTime = place == 1 || place == 3 && erased == nil
                    #expect(network.notes.count - said.count == (hasTime ? 1 : 0), "day \(place)")
                }
            }
        }
    }
}
