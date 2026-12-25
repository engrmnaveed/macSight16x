// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The addresses under an open line, and the time a line shows that is not right to the second (views.md §13.8): the
/// words, as drawn and as VoiceOver reads them.
struct ActivityAddressesTests {
    private static let formatter = FixedRendering.formatter
    private static let now = ActivitySamples.now

    /// Minutes before now of the first and the last sighting, the last `nil` while the connection is open.
    struct Case {
        let first: Double
        let last: Double?
        let shown: String

        init(_ first: Double, _ last: Double?, _ shown: String) {
            self.first = first
            self.last = last
            self.shown = shown
        }
    }

    /// Two times that read the same are one, never "between 9:14 AM and 9:14 AM"; one of another day than the time
    /// after it says its day, since the line's group names only the day the line stands in.
    static let cases = [
        Case(48, 48, "9:14\u{202F}AM"),
        Case(48, 47.5, "9:14\u{202F}AM"),
        Case(37, 5, "between 9:25\u{202F}AM and 9:57\u{202F}AM"),
        Case(32, nil, "since 9:30\u{202F}AM"),
        Case(0, nil, "since 10:02\u{202F}AM"),
        Case(610, 600, "between yesterday at 11:52\u{202F}PM and 12:02\u{202F}AM"),
        Case(610, nil, "since yesterday at 11:52\u{202F}PM"),
        Case(650, 640, "between 11:12\u{202F}PM and 11:22\u{202F}PM"),
        Case(3 * 1440, nil, "since Nov 29 at 10:02\u{202F}AM"),
    ]

    @Test(arguments: cases) func `an address says when it was seen`(_ given: Case) {
        let address = ActivityAddresses.Address(
            text: "198.51.100.40",
            first: Self.now.addingTimeInterval(-given.first * 60),
            last: given.last.map { Self.now.addingTimeInterval(-$0 * 60) }
        )
        #expect(address.shownTime(now: Self.now, formatter: Self.formatter) == given.shown)
        #expect(ActivitySpoken.address(address, now: Self.now, formatter: Self.formatter)
            == SpokenElement(label: "198.51.100.40, \(given.shown)"))
    }

    /// An address says where a program was connected: it never reaches a log or a crash report by being printed.
    @Test func `printing addresses shows none of them`() {
        let addresses = ActivitySamples.claudeAddresses
        for printed in [String(describing: addresses), String(reflecting: addresses)] {
            #expect(printed == "13 addresses")
        }
        for printed in [String(describing: addresses.listed[0]), String(reflecting: addresses.listed[0])] {
            #expect(printed == "<address>")
        }
        var dumped = ""
        dump(addresses, to: &dumped)
        dump(addresses.listed[0], to: &dumped)
        #expect(!dumped.contains("198.51") && !dumped.contains("2001"))
    }

    // MARK: A time that is not right to the second

    private static func line(secondsAgo: Double, isToTheSecond: Bool) -> ActivityLine {
        ActivityLine(
            id: .init(1), actor: .agent, text: "Zed started.", names: [], spoken: "Zed started.",
            time: now.addingTimeInterval(-secondsAgo), isToTheSecond: isToTheSecond
        )
    }

    /// Where Sight only looks, a session's start can be told some seconds early: in its first minute the line has no
    /// age in seconds, as drawn and as read, and from then on it reads as any other.
    @Test func `a time that is not right to the second never shows its seconds`() {
        // In the first minute, what a line says whose time is right to the second. Later both read the same.
        let first: [Double: String] = [
            -30: "Just now", 0: "Just now", 1: "1 second ago", 15: "15 seconds ago", 59.9: "59 seconds ago",
        ]
        let later: [Double: String] = [
            60: "1 min ago", 119: "1 min ago", 3599: "59 min ago", 3600: "9:02\u{202F}AM",
        ]
        for (age, exact) in first.merging(later, uniquingKeysWith: { $1 }) {
            for (isToTheSecond, expected) in [(true, exact), (false, later[age] ?? "Just now")] {
                let line = Self.line(secondsAgo: age, isToTheSecond: isToTheSecond)
                #expect(line.shownTime(now: Self.now, formatter: Self.formatter) == expected, "\(age)")
                #expect(ActivitySpoken.line(line, now: Self.now, formatter: Self.formatter).value == expected)
            }
        }
    }

    /// The table's Time column shows the clock with its seconds, but for a row whose time is not right to one.
    @Test func `a row of the table that is not right to the second shows no seconds`() {
        func row(_ isToTheSecond: Bool) -> ActivityTableRow {
            let sample = ActivityTableSamples.rows[0]
            return ActivityTableRow(
                id: sample.id, actor: sample.actor, time: sample.time, notice: nil, who: sample.who,
                what: sample.what, destination: sample.destination, destinationDetail: nil, sent: sample.sent,
                received: sample.received, verdict: sample.verdict, verdictText: sample.verdictText,
                detail: sample.detail, isToTheSecond: isToTheSecond
            )
        }
        #expect(row(true).shownTime(formatter: Self.formatter) == "10:01:12\u{202F}AM")
        #expect(row(false).shownTime(formatter: Self.formatter) == "10:01\u{202F}AM")
        let spoken = ActivitySpoken.tableRow(row(false), now: Self.now, formatter: Self.formatter).label
        #expect(spoken.hasPrefix("10:01\u{202F}AM, Claude Code"))
    }
}
