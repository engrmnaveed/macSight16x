// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightVitals
import Testing

/// Facts for the status tests: the sample day at 10:02 (copy guide §8), calm, with nothing else unless a test adds it.
enum Status {
    static let now = SampleTime.now

    /// The sample settings, 24-hour with the day first (§7), as the window forms B1 and C6 are written.
    static let context = SentenceContext(
        reserved: Registry.reserved,
        suffixes: Suffixes.bundled,
        formatter: CopyGuideTimelineTests.formatter
    )

    static func watermark(_ time: Date = now) -> Watermark {
        Watermark(connections: .known(time), processes: .known(time), now: now)
    }

    static func facts(
        protection: StatusFacts.Protection = .running,
        holds: StatusFacts.Holds? = nil,
        latestStop: StatusFacts.Stops? = nil,
        agentsPaused: Observed<Bool> = .known(false),
        toReview: Observed<Int> = .known(0),
        busy: Observed<StatusFacts.Busy?> = .known(nil),
        agentsWorking: Observed<Int> = .known(0),
        connectivity: NetworkConnectivity? = .connected,
        newestNotable: Date? = nil,
        gaps: [StreamGap] = [],
        watermark: Watermark = watermark()
    ) throws -> StatusFacts {
        try StatusFacts(
            protection: protection,
            holds: holds,
            latestStop: latestStop,
            agentsPaused: agentsPaused,
            toReview: toReview,
            busy: busy,
            agentsWorking: agentsWorking,
            connectivity: connectivity,
            newestNotable: newestNotable,
            gaps: gaps,
            watermark: watermark
        )
    }

    static func lines(_ facts: StatusFacts, _ place: StatusSentence.Place) -> (String, String?) {
        let lines = StatusSentence.lines(facts, in: place, context: context)
        return (lines.sentence.text, lines.detail?.text)
    }

    /// The sentence and the Glance second line as the guide's §4 table writes a state: one after the other.
    static func tableText(_ facts: StatusFacts) -> String {
        let (sentence, detail) = lines(facts, .glance)
        return [sentence, detail].compactMap(\.self).joined(separator: " ")
    }

    static func claudeCode() throws -> Subject {
        try Subjects.registered("Claude Code")
    }

    /// The window forms the guide quotes after §4's table: "… (B1)", "… (B2)", "… (C6)".
    static func windowForm(_ frame: String) throws -> String {
        let line = try CopyGuide.line(startingWith: "In Glance the sentence can carry")
        let end = try #require(line.range(of: "\" (\(frame))"), "no \(frame) form")
        let start = try #require(line[..<end.lowerBound].range(of: "\"", options: .backwards))
        return String(line[start.upperBound ..< end.lowerBound])
    }
}

/// The status sentences (copy guide §4): the table's sentences exactly, the window forms (B1, B2, C6), Glance's short
/// second line against the window's full sentence, which state wins (the lead's ruling L8), and the number and the time
/// (rulings C3 and L3).
struct StatusSentenceTests {
    @Test func `every state of the table reads as the copy guide writes it`() throws {
        let claudeCode = try Status.claudeCode()
        let cases: [(String, StatusFacts)] = try [
            ("Calm", Status.facts()),
            ("Calm, agents active", Status.facts(agentsWorking: .known(2))),
            ("Busy", Status.facts(busy: .known(StatusFacts.Busy(actor: claudeCode, shareOfCPUInUse: 0.7)))),
            ("Review waiting", Status.facts(toReview: .known(3))),
            ("Held", Status.facts(holds: StatusFacts.Holds(count: 1, first: claudeCode))),
            ("Stopped", Status.facts(latestStop: StatusFacts.Stops(count: 1, actor: claudeCode, time: Status.now))),
            ("Paused", Status.facts(agentsPaused: .known(true))),
            ("First run", Status.facts(protection: .notTurnedOn)),
            ("Protection off", Status.facts(protection: .off)),
        ]
        for (state, facts) in cases {
            #expect(try Status.tableText(facts) == CopyGuide.status(state), "\(state)")
        }
        let failure = try Status.facts(protection: .failed(since: SampleTime.at(10, 1)))
        #expect(try Status.lines(failure, .glance).0 == CopyGuide.status("Failure"))
        // Offline is the second line under "All quiet." (F1), in place of the agents line.
        let offline = try Status.facts(agentsWorking: .known(2), connectivity: .notConnected)
        #expect(try Status.lines(offline, .glance).1 == CopyGuide.status("Offline"))
        #expect(Status.lines(offline, .glance).0 == "All quiet.")
    }

    @Test func `the window's full sentences are the guide's B1, B2 and C6`() throws {
        let calm = try Status.facts(agentsWorking: .known(2), newestNotable: SampleTime.at(9, 40, 7))
        #expect(Status.lines(calm, .window).0 == "All quiet.")
        #expect(try Status.lines(calm, .window).1 == Status.windowForm("B1"))
        let held = try Status.facts(
            holds: StatusFacts.Holds(count: 1, first: Status.claudeCode()),
            agentsWorking: .known(2),
            watermark: Status.watermark(SampleTime.at(9, 40, 20))
        )
        #expect(Status.lines(held, .window).0 == "One thing needs you now.")
        #expect(try Status.lines(held, .window).1 == Status.windowForm("B2"))
        let failed = try Status.facts(protection: .failed(since: SampleTime.at(10, 1)), agentsWorking: .known(2))
        #expect(Status.lines(failed, .window).0 == "Network protection stopped unexpectedly.")
        #expect(try Status.lines(failed, .window).1 == Status.windowForm("C6"))
    }

    /// One call, its place a parameter: Glance's short second line (A3) and the window's full sentence (B1).
    @Test func `the second line in Glance is the short form of the window's`() throws {
        let calm = try Status.facts(agentsWorking: .known(2), newestNotable: SampleTime.at(9, 40, 7))
        #expect(Status.lines(calm, .glance).1 == "2 agents working.")
        #expect(Status.lines(calm, .window).1 == "2 agents are working. Nothing new since 09:40.")
        let one = try Status.facts(agentsWorking: .known(1))
        #expect(Status.lines(one, .glance).1 == "1 agent working.")
        #expect(Status.lines(one, .window).1 == "1 agent is working.")
        // A4 draws no second line under the held sentence in Glance.
        let held = try Status.facts(
            holds: StatusFacts.Holds(count: 1, first: Status.claudeCode()),
            agentsWorking: .known(2)
        )
        #expect(Status.lines(held, .glance).1 == nil)
        let failed = try Status.facts(protection: .failed(since: SampleTime.at(10, 1)))
        #expect(Status.lines(failed, .glance).1 == "Vitals are still live.")
    }

    /// Ruling C3: "One" is the singular, as the guide spells it; more than one is a numeral (a proposal), as are the
    /// singulars the guide does not give. Counts go through the formatter.
    @Test func `the counts are the formatter's, with the guide's one`() throws {
        let claudeCode = try Status.claudeCode()
        #expect(try Status.lines(Status.facts(holds: StatusFacts.Holds(count: 2, first: claudeCode)), .glance).0
            == "2 things need you now.")
        #expect(try Status.lines(Status.facts(holds: StatusFacts.Holds(count: 1450, first: claudeCode)), .glance).0
            == "1,450 things need you now.")
        #expect(try Status.lines(Status.facts(toReview: .known(1)), .glance)
            .0 == "1 thing to review when you have a minute.")
        #expect(try Status.lines(Status.facts(toReview: .known(10238)), .glance).0
            == "10,238 things to review when you have a minute.")
        #expect(try Status.lines(Status.facts(agentsWorking: .known(1450)), .window).1 == "1,450 agents are working.")
    }

    /// Ruling L3: times come from the formatter, in the person's settings: "09:40" in the sample settings, "9:40 AM"
    /// in US English; another day reads as another day.
    @Test func `the times are the formatter's, and another day reads as another day`() throws {
        let calm = try Status.facts(newestNotable: SampleTime.at(9, 40, 7))
        #expect(Status.lines(calm, .window).1 == "Nothing new since 09:40.")
        let american = SentenceContext(
            reserved: Registry.reserved,
            suffixes: Suffixes.bundled,
            formatter: Formats.formatter
        )
        let clock = Formats.formatter.clockTime(SampleTime.at(9, 40))
        #expect(clock.hasPrefix("9:40") && clock.hasSuffix("AM"))
        #expect(StatusSentence.lines(calm, in: .window, context: american).detail?
            .text == "Nothing new since \(clock).")
        let yesterday = try Status.facts(newestNotable: SampleTime.at(9, 40).addingTimeInterval(-86400))
        #expect(Status.lines(yesterday, .window).1 == "Nothing new since yesterday at 09:40.")
        let older = try Status.facts(newestNotable: SampleTime.at(9, 40).addingTimeInterval(-3 * 86400))
        #expect(Status.lines(older, .window).1 == "Nothing new since 6 Dec at 09:40.")
        let earlier = try Status.facts(protection: .failed(since: SampleTime.at(8, 1)))
        #expect(Status.lines(earlier, .window).1 == "It stopped at 08:01. Vitals are still live.")
        let justNow = try Status.facts(protection: .failed(since: SampleTime.at(10, 1, 50)))
        #expect(Status.lines(justNow, .window).1 == "It stopped at 10:01, 10 seconds ago. Vitals are still live.")
    }

    /// §7: "just now" inside a sentence, never "Just now"; and a failure time ahead of now, from a clock that differs,
    /// reads as now, never as a time past.
    @Test func `a failure now or ahead of now reads "just now", inside the sentence`() throws {
        for ahead in [0.0, 0.5, 30, 300, 86400] {
            let failed = try Status.facts(protection: .failed(since: Status.now.addingTimeInterval(ahead)))
            #expect(
                Status.lines(failed, .window).1 == "It stopped at 10:02, just now. Vitals are still live.",
                "\(ahead)"
            )
            #expect(Status.lines(failed, .glance) == (
                "Network protection stopped unexpectedly.",
                "Vitals are still live."
            ))
        }
    }

    /// Ruling L3: the day a time falls on is the formatter's, in the person's time zone, never the Mac's. The two
    /// times straddle midnight in the Mac's own time zone and fall on one day in the formatter's, six hours behind it.
    @Test func `the day is read in the formatter's time zone, not the Mac's`() throws {
        let mac = Calendar.current
        let midnight = mac.startOfDay(for: Status.now)
        let since = midnight.addingTimeInterval(-3600)
        let now = midnight.addingTimeInterval(3600)
        let zone = try #require(TimeZone(secondsFromGMT: mac.timeZone.secondsFromGMT(for: midnight) - 6 * 3600))
        let formatter = SightFormatter(
            locale: Locale(identifier: "en_GB"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: zone
        )
        #expect(!mac.isDate(since, inSameDayAs: now))
        #expect(formatter.calendar.isDate(since, inSameDayAs: now))
        let facts = try Status.facts(
            newestNotable: since,
            watermark: Watermark(connections: .known(now), processes: .known(now), now: now)
        )
        let context = SentenceContext(reserved: Registry.reserved, suffixes: Suffixes.bundled, formatter: formatter)
        #expect(StatusSentence.lines(facts, in: .window, context: context).detail?.text
            == "Nothing new since \(formatter.clockTime(since)).")
    }
}
