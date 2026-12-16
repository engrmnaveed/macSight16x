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

    /// A 4× row reads whole, in column order, from the plain readings: the time, the actor, what happened, the
    /// destination over its host, each amount after its column's title, and the verdict (check 3 of M2-11's plan).
    @Test func `a table row reads its cells in column order`() throws {
        let rows = ActivityTableSamples.rows
        let anthropic = try #require(rows.first)
        #expect(ActivitySpoken.tableRow(anthropic, now: now, formatter: formatter).label == [
            "10:01\u{202F}AM", "Claude Code", "Talking to Anthropic", "Anthropic", "api.anthropic.com",
            "Sent Not known yet", "Received Not known yet", "In scope",
        ].joined(separator: ", "))
        let stopped = try #require(rows.first { $0.verdict == .stoppedByYou })
        let spoken = ActivitySpoken.tableRow(stopped, now: now, formatter: formatter)
        #expect(spoken.label == [
            "9:40\u{202F}AM", "Claude Code", "Tried to send 1.2 MB, kept stopped by you", "Not recognized",
            "files.drop.example", "Sent 0 bytes", "Received 0 bytes", "Stopped by you",
        ].joined(separator: ", "))
        #expect(spoken.value.isEmpty && spoken.hint == nil)
    }

    /// The plain reading, never the styled one: a name of more than one word is quoted, as the feed gives it.
    @Test func `a table row reads the plain readings`() {
        let quoted = "\u{201C}Zed Bob\u{201D}"
        let row = ActivityTableRow(
            id: .init(1), actor: .other, time: now.addingTimeInterval(-86400 - 60), notice: nil,
            who: ActivityCellText(text: "Zed Bob", names: [0 ..< 7], spoken: quoted),
            what: ActivityCellText(text: "Talked to GitHub", names: [10 ..< 16], spoken: "Talked to GitHub"),
            destination: ActivityCellText(text: "GitHub", names: [0 ..< 6], spoken: "GitHub"),
            destinationDetail: nil,
            sent: ActivityAmount(kind: .atLeast, text: "At least 1.2 MB", bytes: 1_200_000),
            received: ActivityAmount(kind: .notKnown, text: "Not known", bytes: nil),
            verdict: .notDecided, verdictText: "Seen only"
        )
        #expect(ActivitySpoken.tableRow(row, now: now, formatter: formatter).label == [
            "10:01\u{202F}AM", "Yesterday", quoted, "Talked to GitHub", "GitHub", "Sent At least 1.2 MB",
            "Received Not known", "Seen only",
        ].joined(separator: ", "), "another day reads its day after the time")
        #expect(row.shownDay(now: now, formatter: formatter) == "Yesterday")
        #expect(ActivityTableSamples.rows.allSatisfy { $0.shownDay(now: now, formatter: formatter) == nil })
    }

    /// A column's title is a button that says how the table is sorted by it.
    @Test func `a header reads its title and how the table is sorted by it`() {
        let time = ActivitySpoken.header(ActivityText.columnTime, isSorted: true, isAscending: false)
        #expect(time.label == "Time" && time.value == "Sorted descending")
        #expect(ActivitySpoken.header("Sent", isSorted: true, isAscending: true).value == "Sorted ascending")
        let actor = ActivitySpoken.header(ActivityText.columnActor, isSorted: false, isAscending: true)
        #expect(actor.label == "Actor" && actor.value.isEmpty)
    }

    /// A gap's row reads its sentence, then the clock time it ended, as drawn.
    @Test func `a gap's row in the table reads its sentence and its time`() throws {
        let gap = try #require(ActivitySamples.gaps.first)
        let spoken = ActivitySpoken.tableGap(gap, formatter: formatter)
        #expect(spoken.label == "Sight wasn't running from 3:25\u{202F}AM to 7:41\u{202F}AM.")
        #expect(spoken.value == "7:41\u{202F}AM")
    }

    /// The table's fixed words: B4's column titles and its card's name, and the proposals.
    @Test func `the table's fixed words`() {
        #expect([
            ActivityText.columnTime, ActivityText.columnActor, ActivityText.columnWhat, ActivityText.columnDestination,
            ActivityText.columnSent, ActivityText.columnReceived, ActivityText.columnVerdict,
        ] == ["Time", "Actor", "What happened", "Destination", "Sent", "Received", "Verdict"])
        #expect(ActivityText.table == "Activity table")
        #expect(ActivityText.amount("Sent", "2.1 MB") == "Sent 2.1 MB")
        #expect(ActivityText.depthNotYet == "Not available in Activity yet")
    }
}
