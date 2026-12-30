// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What VoiceOver reads for a line that opens to its addresses and for an hour that folds (views.md §13.8): whether
/// each is open, and of a closed hour whose lines it holds.
extension ActivitySpokenTests {
    private static let formatter = FixedRendering.formatter
    private static let now = ActivitySamples.now

    @Test func `a line that opens says whether it is open, after its time`() {
        let line = ActivitySamples.openLine
        for (isOpen, state) in [(false, "Collapsed"), (true, "Expanded")] {
            let spoken = ActivitySpoken.line(line, now: Self.now, formatter: Self.formatter, isOpen: isOpen)
            #expect(spoken == SpokenElement(
                label: "Claude Code was connected to 13 addresses.", value: "50 min ago, \(state)"
            ))
        }
        let one = ActivitySamples.looks.lines[0]
        #expect(ActivitySpoken.line(one, now: Self.now, formatter: Self.formatter, isOpen: true).value == "1 min ago")
    }

    /// While it is closed an hour says whose lines it holds, which its lines say themselves once it is open.
    @Test func `an hour that folds says whether it is open, and while closed whose lines it holds`() throws {
        let timeline = ActivitySamples.longDay
        let groups = ActivityGroups.make(
            timeline.entries(.all), now: Self.now, calendar: Self.formatter.calendar, programs: timeline.programs
        )
        #expect(groups.count == 11)
        let past = try #require(groups.first { $0.hour == ActivitySamples.hour(8) })
        #expect(ActivitySpoken.header(past, now: Self.now, formatter: Self.formatter, isOpen: false) == SpokenElement(
            label: "8:00\u{202F}AM to 9:00\u{202F}AM. Claude Code, Codex, OpenClaw, and 7 more.",
            value: "24 events, Collapsed"
        ))
        #expect(ActivitySpoken.header(past, now: Self.now, formatter: Self.formatter, isOpen: true) == SpokenElement(
            label: "8:00\u{202F}AM to 9:00\u{202F}AM", value: "24 events, Expanded"
        ))
        var unnamed = past
        unnamed.programs = nil
        #expect(ActivitySpoken.header(unnamed, now: Self.now, formatter: Self.formatter, isOpen: false).label
            == "8:00\u{202F}AM to 9:00\u{202F}AM")
    }

    /// A closed hour says how many of its lines are still in sight for what is connected, and that the rest is closed.
    /// An open one shows them all, and says only its count.
    @Test func `a closed hour says how much is still connected in it`() throws {
        let timeline = ActivitySamples.longDay
        let groups = ActivityGroups.make(
            timeline.entries(.all), now: Self.now, calendar: Self.formatter.calendar, programs: timeline.programs
        )
        let past = try #require(groups.first { $0.hour == ActivitySamples.hour(6) })
        #expect(ActivitySpoken.header(past, now: Self.now, formatter: Self.formatter, isOpen: true) == SpokenElement(
            label: "6:00\u{202F}AM to 7:00\u{202F}AM", value: "24 events, Expanded"
        ))
        #expect(ActivitySpoken.header(past, now: Self.now, formatter: Self.formatter, isOpen: false) == SpokenElement(
            label: "6:00\u{202F}AM to 7:00\u{202F}AM. Claude Code, Codex, OpenClaw, and 7 more.",
            value: "24 events, 1 still connected, Collapsed"
        ))
        #expect(groups[0].goingOnCount == 3)
        #expect(ActivitySpoken.header(groups[0], now: Self.now, formatter: Self.formatter, isOpen: true)
            == SpokenElement(label: "10:00\u{202F}AM to now", value: "4 events, Expanded"))
        #expect(
            ActivitySpoken.header(groups[0], now: Self.now, formatter: Self.formatter, isOpen: false).value
                == "4 events, 3 still connected, Collapsed",
            "the present hour too, where the person closed it"
        )
        // An hour with nothing to put away has no state to say, and all of it is in sight.
        let alone = ActivityGroup(title: past.title, entries: past.entries.filter(\.staysInSight))
        #expect(ActivitySpoken.header(alone, now: Self.now, formatter: Self.formatter) == SpokenElement(
            label: "6:00\u{202F}AM to 7:00\u{202F}AM", value: "1 event"
        ))
    }
}
