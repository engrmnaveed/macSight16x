// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What a chart says about the history it cannot draw (M1-13 plan §2 and §3): where its record begins, that older
/// history could not be had, and each break in its line, with the times, pinned word for word. US English puts a
/// narrow no-break space (U+202F) before "AM" and "PM".
struct ChartNoteTests {
    private static let formatter = VitalsFixture.formatter
    /// 10:02 on 2 December 2026, UTC.
    private static let now = VitalsFixture.now

    /// A time on the day of `now`, or `days` before it, at an hour and minute, in UTC.
    private static func at(_ hour: Int, _ minute: Int, daysBefore days: Int = 0) -> Date {
        let midnight = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 86400).rounded(.down) * 86400)
        return midnight.addingTimeInterval(Double(-days * 86400 + hour * 3600 + minute * 60))
    }

    private static func span(_ from: Date, _ to: Date) -> DateInterval {
        DateInterval(start: from, end: to)
    }

    /// A note, and the caption and the spoken breaks it gives.
    struct Case: Sendable, CustomTestStringConvertible {
        let note: ChartNote
        let caption: String?
        let spoken: String?
        let about: String
        var testDescription: String {
            about
        }
    }

    @Test(arguments: [
        Case(note: .none, caption: nil, spoken: nil, about: "nothing to say"),
        Case(
            note: ChartNote(recordedSince: at(9, 14)),
            caption: "Recorded since 9:14\u{202F}AM", spoken: nil, about: "recorded since earlier today"
        ),
        Case(
            note: ChartNote(recordedSince: at(15, 0, daysBefore: 1)),
            caption: "Recorded since yesterday", spoken: nil, about: "recorded since yesterday"
        ),
        Case(
            note: ChartNote(recordedSince: at(15, 0, daysBefore: 4)),
            caption: "Recorded since Nov 28", spoken: nil, about: "recorded since an earlier day"
        ),
        Case(
            note: ChartNote(recordedSince: at(9, 14), missingHistory: .init(reason: .notOpen, shown: .lastHour)),
            caption: "Sight couldn't open its history, so only the last hour is shown.", spoken: nil,
            about: "history that did not open"
        ),
        Case(
            note: ChartNote(missingHistory: .init(reason: .notRead, shown: .lastHour)),
            caption: "Sight couldn't read its history, so only the last hour is shown.", spoken: nil,
            about: "history that could not be read"
        ),
        Case(
            note: ChartNote(breaks: [span(at(1, 10), at(6, 55))]),
            caption: nil, spoken: "No readings from 1:10\u{202F}AM to 6:55\u{202F}AM.", about: "a break today"
        ),
        Case(
            note: ChartNote(breaks: [span(at(23, 10, daysBefore: 1), at(6, 55))]),
            caption: nil, spoken: "No readings from yesterday at 11:10\u{202F}PM to 6:55\u{202F}AM.",
            about: "a break overnight"
        ),
        Case(
            note: ChartNote(breaks: [span(at(1, 10, daysBefore: 4), at(6, 55, daysBefore: 4))]),
            caption: nil, spoken: "No readings from Nov 28 at 1:10\u{202F}AM to Nov 28 at 6:55\u{202F}AM.",
            about: "a break on an earlier day"
        ),
        Case(
            note: ChartNote(breaks: [span(at(9, 55), now)], endsInBreak: true),
            caption: nil, spoken: "No readings since 9:55\u{202F}AM.", about: "a break that lasts until now"
        ),
    ])
    func `a note in words`(test: Case) {
        #expect(test.note.caption(now: Self.now, formatter: Self.formatter) == test.caption)
        #expect(test.note.spokenBreaks(now: Self.now, formatter: Self.formatter) == test.spoken)
        #expect(test.note.hasBreaks == (test.spoken != nil))
    }

    // MARK: The review's rulings (C3, C5)

    /// Ruling C3: when history could not be had, the caption says what the chart shows: the last hour only when the
    /// sampler holds it, otherwise since when it has read, and that it has read nothing when it has not.
    @Test(arguments: [
        Case(
            note: ChartNote(missingHistory: .init(reason: .notOpen, shown: .since(at(9, 53)))),
            caption: "Sight couldn't open its history, so this chart shows only what it has read since"
                + " 9:53\u{202F}AM.",
            spoken: nil, about: "no store, ten minutes read"
        ),
        Case(
            note: ChartNote(missingHistory: .init(reason: .notRead, shown: .since(at(23, 58, daysBefore: 1)))),
            caption: "Sight couldn't read its history, so this chart shows only what it has read since yesterday"
                + " at 11:58\u{202F}PM.",
            spoken: nil, about: "a failed read, read since before midnight"
        ),
        Case(
            note: ChartNote(missingHistory: .init(reason: .notOpen, shown: .nothing)),
            caption: "Sight couldn't open its history, and has read nothing for this chart yet.",
            spoken: nil, about: "no store, nothing read"
        ),
        Case(
            note: ChartNote(missingHistory: .init(reason: .notRead, shown: .nothing)),
            caption: "Sight couldn't read its history, and has read nothing for this chart yet.",
            spoken: nil, about: "a failed read, nothing read"
        ),
    ])
    func `missing history says what the chart shows`(test: Case) {
        #expect(test.note.caption(now: Self.now, formatter: Self.formatter) == test.caption)
    }

    /// Ruling C5: a break a reading has ended reads "from … to …" even when that reading is under a second old; one
    /// with nothing known after it reads "since …" however long ago it began; and one shorter than a minute is read
    /// with its length (ruling E5), never "from 6:51 PM to 6:51 PM".
    @Test(arguments: [
        Case(
            note: ChartNote(breaks: [span(at(10, 0), now.addingTimeInterval(-0.4))]),
            caption: nil, spoken: "No readings from 10:00\u{202F}AM to 10:01\u{202F}AM.",
            about: "ended by a reading under a second old"
        ),
        Case(
            note: ChartNote(breaks: [span(at(9, 53), at(9, 54))], endsInBreak: true),
            caption: nil, spoken: "No readings since 9:53\u{202F}AM.", about: "nothing known after it"
        ),
        Case(
            note: ChartNote(breaks: [span(at(9, 51).addingTimeInterval(10), at(9, 51).addingTimeInterval(40))]),
            caption: nil, spoken: "No readings for 30 seconds at 9:51\u{202F}AM.", about: "a short break"
        ),
        Case(
            note: ChartNote(breaks: [span(at(10, 1).addingTimeInterval(30), now)], endsInBreak: true),
            caption: nil, spoken: "No readings since 10:01\u{202F}AM.", about: "a short break that goes on"
        ),
        Case(
            note: ChartNote(breaks: [span(at(9, 0), at(9, 10)), span(at(9, 50), now)], endsInBreak: true),
            caption: nil,
            spoken: "No readings from 9:00\u{202F}AM to 9:10\u{202F}AM. No readings since 9:50\u{202F}AM.",
            about: "only the newest break goes on"
        ),
    ])
    func `a break's words are true however it ends`(test: Case) {
        #expect(test.note.spokenBreaks(now: Self.now, formatter: Self.formatter) == test.spoken)
    }

    // MARK: The second check's rulings (E5)

    /// Ruling E5: a break shorter than a minute is said with its length, as the formatter counts seconds (copy guide
    /// §7), at the time it began, even when its two ends fall in different minutes. A part second counts as one, so a
    /// break is never "0 seconds".
    @Test(arguments: [
        Case(
            note: ChartNote(breaks: [span(at(9, 51).addingTimeInterval(10), at(9, 51).addingTimeInterval(22))]),
            caption: nil, spoken: "No readings for 12 seconds at 9:51\u{202F}AM.", about: "twelve seconds"
        ),
        Case(
            note: ChartNote(breaks: [span(at(9, 51).addingTimeInterval(50), at(9, 52).addingTimeInterval(10))]),
            caption: nil, spoken: "No readings for 20 seconds at 9:51\u{202F}AM.", about: "across a minute's edge"
        ),
        Case(
            note: ChartNote(breaks: [span(at(9, 51).addingTimeInterval(10), at(9, 51).addingTimeInterval(11))]),
            caption: nil, spoken: "No readings for 1 second at 9:51\u{202F}AM.", about: "one second"
        ),
        Case(
            note: ChartNote(breaks: [span(at(9, 51).addingTimeInterval(10), at(9, 51).addingTimeInterval(10.95))]),
            caption: nil, spoken: "No readings for 1 second at 9:51\u{202F}AM.", about: "less than a second"
        ),
        Case(
            note: ChartNote(breaks: [span(at(9, 51), at(9, 52))]),
            caption: nil, spoken: "No readings from 9:51\u{202F}AM to 9:52\u{202F}AM.", about: "a whole minute"
        ),
    ])
    func `a break shorter than a minute is said with its length`(test: Case) {
        #expect(test.note.spokenBreaks(now: Self.now, formatter: Self.formatter) == test.spoken)
    }

    /// Ruling E5: when New York's clocks go back at 2:00 AM on 1 November 2026, an hour's break from 1:30 AM EDT to
    /// 1:30 AM EST has two ends that read the same. It is said with its length, never as less than a minute.
    @Test func `a break whose two ends read the same across a clock change is said with its length`() throws {
        let newYork = try SightFormatter(
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: #require(TimeZone(identifier: "America/New_York"))
        )
        // 05:30 and 06:30 UTC on 1 November 2026; now is 11:00 AM EST that day.
        let start = Date(timeIntervalSince1970: 1_793_511_000)
        let note = ChartNote(breaks: [Self.span(start, start.addingTimeInterval(3600))])
        let now = start.addingTimeInterval(37800)
        #expect(newYork.clockTime(start) == newYork.clockTime(start.addingTimeInterval(3600)))
        #expect(note.spokenBreaks(now: now, formatter: newYork) == "No readings for 1 h at 1:30\u{202F}AM.")
    }

    @Test func `a note with no break does not end in one`() {
        #expect(ChartNote(endsInBreak: true).endsInBreak == false)
    }

    /// VoiceOver reads the three newest breaks with their times and counts the rest, so a week with a break every
    /// night is not read out night by night.
    @Test func `only the newest breaks are read with their times`() {
        let breaks = (0 ..< 5).map { Self.span(Self.at(1, 0, daysBefore: 4 - $0), Self.at(2, 0, daysBefore: 4 - $0)) }
        let note = ChartNote(breaks: breaks.reversed())
        let expected = [
            "2 earlier breaks.",
            "No readings from Nov 30 at 1:00\u{202F}AM to Nov 30 at 2:00\u{202F}AM.",
            "No readings from yesterday at 1:00\u{202F}AM to yesterday at 2:00\u{202F}AM.",
            "No readings from 1:00\u{202F}AM to 2:00\u{202F}AM.",
        ].joined(separator: " ")
        #expect(note.spokenBreaks(now: Self.now, formatter: Self.formatter) == expected)
        let four = ChartNote(breaks: Array(breaks.suffix(4)))
        #expect(four.spokenBreaks(now: Self.now, formatter: Self.formatter)?.hasPrefix("1 earlier break. ") == true)
    }

    @Test func `breaks are kept oldest first and survive coding`() throws {
        let breaks = [Self.span(Self.at(5, 0), Self.at(6, 0)), Self.span(Self.at(1, 0), Self.at(2, 0))]
        let note = ChartNote(
            recordedSince: Self.at(0, 30),
            missingHistory: .init(reason: .notRead, shown: .since(Self.at(0, 30))),
            breaks: breaks,
            endsInBreak: true
        )
        #expect(note.breaks == breaks.reversed())
        let decoded = try JSONDecoder().decode(ChartNote.self, from: JSONEncoder().encode(note))
        #expect(decoded == note)
        let unordered = try JSONEncoder().encode(["breaks": breaks])
        #expect(try JSONDecoder().decode(ChartNote.self, from: unordered).breaks == breaks.reversed())
    }

    @Test func `a break is explained in one sentence`() {
        #expect(ChartNote.breakExplanation == "A break in a line is a time when nothing was read.")
    }
}
