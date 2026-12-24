// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What a gap's line says where why Sight could not see is not known, and what tells one line from another (views.md
/// §13.8). The words of the reasons that are known are `ActivityStateTests`'s.
struct ActivityGapLineTests {
    static let formatter = FixedRendering.formatter
    static let now = ActivitySamples.now

    /// Every reason a gap can be given with, known or not.
    static let reasons = GapReason.allCases.map(Observed.known) + UnknownReason.allCases.map(Observed.unknown)

    /// The sample day's 3:25 to 7:41 for a line with this reason, or other times, in minutes before now.
    static func line(
        _ reason: Observed<GapReason>,
        from: Double = 397,
        to: Double = 141
    ) -> ActivityGapLine {
        ActivityGapLine(
            from: now.addingTimeInterval(-from * 60), to: now.addingTimeInterval(-to * 60), reason: reason,
            now: now, formatter: formatter
        )
    }

    @Test(arguments: UnknownReason.allCases)
    func `a gap whose reason is not known says that Sight wasn't looking, and no reason`(_ why: UnknownReason) {
        #expect(Self.line(.unknown(why)).text == "Sight wasn't looking from 3:25\u{202F}AM to 7:41\u{202F}AM.")
    }

    /// "Wasn't running" is a reason like any other: it is said where it is known, and nowhere else.
    @Test(arguments: reasons)
    func `only a gap known to be one in which Sight wasn't running says so`(_ reason: Observed<GapReason>) {
        let text = Self.line(reason).text
        #expect(text.contains("running") == (reason == .known(.notRunning)), "\(text)")
        #expect(text.contains("looking") == (!reason.isKnown || reason == .known(.notLooking)), "\(text)")
    }

    @Test func `one with no known reason that began on an earlier day says the day`() {
        #expect(Self.line(.unknown(.notReported), from: 16 * 60, to: 60).text
            == "Sight wasn't looking from yesterday at 6:02\u{202F}PM to 9:02\u{202F}AM.")
    }

    @Test func `it is read aloud as it is drawn, in the timeline and in the table`() {
        let line = Self.line(.unknown(.notReported))
        let spoken = SpokenElement(
            label: "Sight wasn't looking from 3:25\u{202F}AM to 7:41\u{202F}AM.", value: "7:41\u{202F}AM"
        )
        #expect(ActivitySpoken.gap(line, now: Self.now, formatter: Self.formatter) == spoken)
        #expect(ActivitySpoken.tableGap(line, now: Self.now, formatter: Self.formatter) == spoken)
    }

    @Test func `a line is told from another by its gap's two times and its reason`() {
        let lines = Self.reasons.map { Self.line($0) }
            + [Self.line(.known(.notRunning), from: 398), Self.line(.known(.notRunning), to: 140)]
        #expect(Set(lines.map(\.id)).count == lines.count)
        #expect(Self.line(.unknown(.notReported)).id == Self.line(.unknown(.notReported)).id)
        #expect(lines.allSatisfy { $0.time == $0.to })
    }
}
