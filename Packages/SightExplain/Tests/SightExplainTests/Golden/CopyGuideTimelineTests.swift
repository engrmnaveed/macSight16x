// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import Testing

/// The copy guide's sample day (§8), worded: the timeline the guide prints, row for row and in its order, from the
/// sample day's connections and session starts (`SampleDay`), grouped (`BurstGrouper`), worded and ordered
/// (`ConnectionTimeline`, `Sentence.sessionStart`). The expected words are read from the guide itself, so a change to
/// either side fails here.
///
/// It is read twice, at the two clock times of §8: at 10:02, where the 09:40 row reads as the "Two clock times"
/// paragraph says, and at 09:40:20, while the hold waits, with the rows up to then and the row's own "Held:" sentence.
/// Times are written as the guide's examples are, 24-hour (§7), on the sample day's clock.
///
/// The 09:39 read of the credentials file is not a connection: its pattern (§3, Sensitive read) is pull request E's.
/// Until E words it, it is a known issue, which fails once E's template makes it pass, so that the marker is taken out.
struct CopyGuideTimelineTests {
    static let timeline = "**Timeline, newest first:**"

    /// The row whose words are not a connection's or a session start's.
    static let read = "09:39"

    /// The sample settings: a 24-hour clock with the day first (§7), on the sample day's clock (UTC).
    static let formatter = SightFormatter(
        locale: Locale(identifier: "en_GB"),
        calendar: Calendar(identifier: .gregorian),
        timeZone: .gmt
    )

    static var context: SentenceContext {
        SentenceContext(
            reserved: BundledRegistry.registry.map(ReservedNames.init(registry:)) ?? .withoutRegistry,
            suffixes: Suffixes.bundled,
            formatter: formatter
        )
    }

    /// A row as the guide prints it, and as the timeline gives it.
    struct Row: Equatable, CustomTestStringConvertible {
        let time: String
        let sentence: String

        var testDescription: String {
            "\(time) \(sentence)"
        }
    }

    /// The guide's rows. The 09:40 row holds both of its sentences: the one at 09:40, and in brackets a pointer to the
    /// one 10:02 screens show, which the "Two clock times" paragraph writes out.
    static func guideRows(at moment: Moment) throws -> [Row] {
        let rows = try CopyGuide.table(after: timeline).map { cells in
            try Row(time: #require(cells.first), sentence: #require(cells.last))
        }
        let resolved = try stoppedSentence()
        return rows.compactMap { row in
            guard moment == .now || row.time <= "09:40" else { return nil }
            guard let bracket = row.sentence.range(of: " (On 10:02 screens:") else { return row }
            let sentence = moment == .now ? resolved : String(row.sentence[..<bracket.lowerBound])
            return Row(time: row.time, sentence: sentence)
        }
    }

    /// The 09:40 line as 10:02 screens show it, from the guide's "Two clock times" paragraph.
    static func stoppedSentence() throws -> String {
        let paragraph = try CopyGuide.line(startingWith: "**Two clock times.**")
        let start = try #require(paragraph.range(of: "the 09:40 line reads \""), "no 09:40 line in the paragraph")
        let rest = paragraph[start.upperBound...]
        let end = try #require(rest.range(of: "\""), "the 09:40 line is not closed")
        return String(rest[..<end.lowerBound])
    }

    /// The two clock times of §8.
    enum Moment: CaseIterable, CustomTestStringConvertible {
        /// 10:02, "now" on every screen but those about the hold.
        case now
        /// 09:40:20, while the hold waits: 13 seconds after it, 11 before the person answers.
        case holdWaits

        var time: Date {
            switch self {
            case .now: SampleTime.now
            case .holdWaits: SampleTime.at(9, 40, 20)
            }
        }

        var testDescription: String {
            self == .now ? "at 10:02" : "at 09:40:20"
        }
    }

    /// The timeline at a moment: the lines of the connections the store had read by then, and the session starts by
    /// then, newest first, in a reading: the styled one, which quotes only a name with punctuation, as the guide's
    /// sentences read (ruling G2 on M2-10).
    static func rendered(at moment: Moment, _ kind: SentenceReading.Kind = .styled) throws -> [Row] {
        let day = try SampleDay()
        let watermark = SampleTime.watermark(moment.time)
        let lines = ConnectionTimeline.lines(
            of: day.bursts(through: moment.time),
            at: watermark,
            depth: .glance,
            context: context
        )
        var timed = lines.map { (time: $0.time, sentence: $0.sentence.reading(kind).text) }
        for start in day.starts where start.start <= moment.time {
            try timed.append((time: start.start, sentence: sessionStart(start).reading(kind).text))
        }
        return timed
            .sorted { $0.time > $1.time }
            .map { Row(time: formatter.clockTime($0.time), sentence: $0.sentence) }
    }

    /// A session start in pull request A's template. The words for a session start from its input are pull request
    /// E's; this makes the names as E will.
    static func sessionStart(_ start: SessionStart) throws -> Sentence {
        var entry: RegistryEntry?
        if case let .registered(registered) = start.subject.name {
            entry = registered
        }
        let agent = try SentenceName(agent: #require(entry, "the sample day's agents are the registry's"))
        let project: Observed<SentenceName> = switch start.project {
        case let .known(text): .known(SentenceName(observed: text, reserved: context.reserved))
        case let .unknown(reason): .unknown(reason)
        }
        return Sentence.sessionStart(agent: agent, project: project, depth: .glance)
    }

    @Test(arguments: Moment.allCases)
    func `the sample day reads as the guide's timeline, row for row`(_ moment: Moment) throws {
        let expected = try Self.guideRows(at: moment).filter { $0.time != Self.read }
        let rendered = try Self.rendered(at: moment)
        #expect(rendered == expected)
        for (index, row) in expected.enumerated() where index < rendered.count {
            #expect(rendered[index] == row, "row \(index + 1)")
        }
    }

    /// The rows above are sorted by time once the session starts are among them, so this holds the timeline to the
    /// guide's order by itself: its connection lines, in the order it gives them, are the guide's connection rows.
    @Test(arguments: Moment.allCases)
    func `the timeline gives the guide's connection rows in the guide's order, by itself`(_ moment: Moment) throws {
        let day = try SampleDay()
        let starts = try day.starts.filter { $0.start <= moment.time }.map { start in
            try Row(time: Self.formatter.clockTime(start.start), sentence: Self.sessionStart(start).text)
        }
        let expected = try Self.guideRows(at: moment).filter { $0.time != Self.read && !starts.contains($0) }
        let lines = ConnectionTimeline.lines(
            of: day.bursts(through: moment.time),
            at: SampleTime.watermark(moment.time),
            depth: .glance,
            context: Self.context
        )
        #expect(lines.map { line in
            Row(time: Self.formatter.clockTime(line.time), sentence: line.sentence.reading(.styled).text)
        } == expected)
    }

    /// The sample day names its agents by the registry and its project and tools by one word each, so no row differs
    /// in the plain reading, which quotes an observed name of more than one word (ruling G2 on M2-10).
    @Test(arguments: Moment.allCases)
    func `no row of the sample day reads otherwise in the plain reading`(_ moment: Moment) throws {
        #expect(try Self.rendered(at: moment, .plain) == Self.rendered(at: moment, .styled))
    }

    @Test(arguments: Moment.allCases)
    func `the read of the credentials file has its row, once pull request E words it`(_ moment: Moment) throws {
        let expected = try Self.guideRows(at: moment)
        #expect(expected.contains { $0.time == Self.read })
        let rendered = try Self.rendered(at: moment)
        withKnownIssue("The Sensitive read pattern (§3) is pull request E's.") {
            #expect(rendered == expected)
        }
    }

    @Test func `at 10:02 the hold reads as kept stopped, and while it waits as held`() throws {
        let now = try Self.rendered(at: .now)
        let waiting = try Self.rendered(at: .holdWaits)
        #expect(now.contains { $0.time == "09:40" && $0.sentence.hasPrefix("Stopped: ") })
        #expect(waiting.contains { $0.time == "09:40" && $0.sentence.hasSuffix("Waiting for you.") })
        #expect(!waiting.contains { $0.time > "09:40" })
    }
}
