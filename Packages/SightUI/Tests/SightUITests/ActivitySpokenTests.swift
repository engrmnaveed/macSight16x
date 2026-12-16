// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What VoiceOver reads for a line, word for word (views.md §13.5, check 3 of M2-11's plan): one element, the plain
/// reading as its label and the time it shows as its value; and the timeline's own fixed words.
struct ActivitySpokenTests {
    private let formatter = FixedRendering.formatter
    private let now = ActivitySamples.now

    /// A name of more than one word is quoted in the plain reading, which is what VoiceOver gets, while the drawn text
    /// is the styled reading, which sets the name apart by its style.
    @Test func `a line reads its plain reading, then its time`() {
        let line = ActivityLine(
            id: .init(1),
            actor: .other,
            text: "Zed Bob talked to GitHub.",
            names: [0 ..< 7, 18 ..< 24],
            spoken: "\u{201C}Zed Bob\u{201D} talked to GitHub.",
            time: now.addingTimeInterval(-60)
        )
        let spoken = ActivitySpoken.line(line, now: now, formatter: formatter)
        #expect(spoken.label == "\u{201C}Zed Bob\u{201D} talked to GitHub.")
        #expect(spoken.value == "1 min ago")
        #expect(spoken.hint == nil)
    }

    /// Within the hour the time is relative; before it, the clock time, in the formatter's locale (US English here,
    /// with its narrow no-break space before "AM"); under a second, "Just now".
    @Test func `the time is the formatter's timestamp, as the row shows it`() {
        let times: [(TimeInterval, String)] = [
            (0, "Just now"), (-22 * 60, "22 min ago"), (-77 * 60, "8:45\u{202F}AM"),
        ]
        for (offset, expected) in times {
            let line = ActivityLine(
                id: .init(1), actor: .agent, text: "Zed", names: [], spoken: "Zed", time: now.addingTimeInterval(offset)
            )
            #expect(line.shownTime(now: now, formatter: formatter) == expected)
            #expect(ActivitySpoken.line(line, now: now, formatter: formatter).value == expected)
        }
    }

    @Test func `the timeline's fixed words`() {
        #expect(ActivityText.feed == "Activity feed")
        #expect(ActivityText.connectionsNotVisible == "Connections aren't visible yet.")
    }
}
