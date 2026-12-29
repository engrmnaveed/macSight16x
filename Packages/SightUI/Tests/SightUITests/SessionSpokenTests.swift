// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// What VoiceOver reads for a session's page and the words under its timeline, word for word (views.md §14.8). Whether
/// a view attaches each of these needs an accessibility harness, which is M1-17's (views.md §3).
struct SessionSpokenTests {
    typealias Samples = SessionSamples
    typealias Timeline = AgentSessionTimeline

    private let formatter = FixedRendering.formatter
    /// The space the fixed formatter puts before a day period.
    private let space = "\u{202F}"

    private func layout(_ timeline: Timeline, width: CGFloat = 680) -> SessionTimelineLayout {
        SessionTimelineLayout(timeline, width: width, calendar: formatter.calendar)
    }

    private func network(_ timeline: Timeline) -> SpokenElement {
        SessionSpoken.network(timeline, tallest: layout(timeline).network.tallest, formatter: formatter)
    }

    // MARK: The header and the sentence

    /// The project is heard in quotation marks, as the page's maker gives it (`SessionSamplesTests` compares the two).
    @Test func `the header is the name, what it is, its project and its state`() {
        #expect(SessionSpoken.header(Samples.header)
            == SpokenElement(label: "Claude Code, Agent, “acme-api”, Working for 50 min"))
        #expect(SessionSpoken.header(Samples.bot.header).label == "OpenClaw, Bot, Always on · 19 days")
        #expect(SessionSpoken.header(Samples.inTerminal.header).label
            == "Claude Code, Agent, “acme-api” · Inside Terminal, Working for 50 min")
    }

    @Test func `a name is read from its plain reading, never from the text drawn`() {
        let header = AgentSessionHeader(
            kind: .agent, name: AgentWords(name: "drawn", spoken: "plain name"),
            project: AgentWords(name: "Idle 3 h", spoken: "\"Idle 3 h\""), state: AgentWords(plain: "Working")
        )
        #expect(SessionSpoken.header(header).label == "plain name, Agent, \"Idle 3 h\", Working")
    }

    @Test func `the sentence's name is set apart at its place, and one out of place is not`() {
        let marked = Samples.sentence.text.runs.filter { $0[ActivityNameRun.self] != nil }
        #expect(marked.map { String(Samples.sentence.text[$0.range].characters) } == ["Claude Code"])
        #expect(marked.first?.font == AgentSessionSummary.nameFont)
        let wrong = AgentSessionSummary(text: "short", names: [2 ..< 99, 3 ..< 3], spoken: "short")
        #expect(wrong.text.runs.allSatisfy { $0[ActivityNameRun.self] == nil })
    }

    @Test func `the header's line sets the project in ink, before the state`() {
        let line = SessionHeaderView.line(Samples.header)
        #expect(String(line.characters) == "acme-api · Working for 50 min")
        let inked = line.runs.filter { $0.foregroundColor == SightColor.ink }
        #expect(inked.map { String(line[$0.range].characters) } == ["acme-api"])
        #expect(String(SessionHeaderView.line(Samples.bot.header).characters) == "Always on · 19 days")
    }

    // MARK: The lanes

    @Test func `the lanes are read with their totals, their marks and the time of each`() {
        #expect(SessionSpoken.commands(Samples.watched.commands)
            == SpokenElement(label: "Commands", value: "212 commands"))
        #expect(network(Samples.watched) == SpokenElement(
            label: "Network",
            value: "14 services, 2 new. Most at once: 38 MB, at 9:14\(space)AM. "
                + "9:26\(space)AM. New: a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time. "
                + "9:40\(space)AM. Stopped: Claude Code tried to send 1.2 MB to files.drop.example. "
                + "You kept it stopped."
        ))
        #expect(SessionSpoken.files(Samples.watched, formatter: formatter) == SpokenElement(
            label: "Files", value: "1 sensitive read. 9:39\(space)AM. Read your AWS credentials file."
        ))
    }

    @Test func `a lane that is not watched reads why, and a lower bound reads at least`() throws {
        let bot = try #require(Samples.bot.timeline)
        #expect(SessionSpoken.commands(bot.commands)
            == SpokenElement(label: "Commands", value: "Commands aren't being watched."))
        #expect(network(bot).value == "At least 2 services and at least 1 address. "
            + "Most at once: at least 2.6 MB, at 6:00\(space)AM. 10:01\(space)AM. Held: OpenClaw tried to send 4.0 KB "
            + "to an address Sight doesn't recognize (198.51.100.77). Waiting for you.")
        #expect(SessionSpoken.files(bot, formatter: formatter)
            == SpokenElement(label: "Files", value: "Sight isn't watching files."))
        let off = Samples.timeline(network: .notWatched("Connections aren't being watched."))
        #expect(network(off).value == "Connections aren't being watched.")
    }

    @Test func `with no amount known, no amount is read`() {
        let timeline = Samples.timeline(
            network: .seen([Samples.bar(20, .notKnown)], of: .data, marks: [], total: "2 services")
        )
        #expect(network(timeline).value == "2 services.")
    }

    /// Where nothing counts data the bars are the connections Sight saw, and are read as that: seen, and not busy.
    @Test func `the tallest slice is read in connections where they are what is counted`() {
        let value = { (amount: Timeline.Bar.Amount) in
            network(Samples.timeline(network: .seen(
                [Samples.bar(14, amount), Samples.bar(20, .exact(1))], of: .connections, marks: [],
                total: "At least 5 addresses"
            ))).value
        }
        #expect(value(.exact(4)) == "At least 5 addresses. Most seen: 4 connections, at 9:14\(space)AM.")
        #expect(value(.exact(1)) == "At least 5 addresses. Most seen: 1 connection, at 9:14\(space)AM.")
        #expect(value(.atLeast(1)) == "At least 5 addresses. Most seen: at least 1 connection, at 9:14\(space)AM.")
        #expect(value(.atLeast(1204))
            == "At least 5 addresses. Most seen: at least 1,204 connections, at 9:14\(space)AM.")
    }

    @Test func `a lane with no total is read as its name and what stands out on it`() {
        let mark = Timeline.Mark(notice: .new, time: Samples.time(9, 20), spoken: "A mark.")
        let timeline = Samples.timeline(
            commands: .seen([], total: nil), network: .seen([], of: .data, marks: [mark], total: nil),
            files: .seen([], total: nil)
        )
        #expect(SessionSpoken.commands(timeline.commands) == SpokenElement(label: "Commands"))
        #expect(network(timeline) == SpokenElement(label: "Network", value: "9:20\(space)AM. A mark."))
        #expect(SessionSpoken.files(timeline, formatter: formatter) == SpokenElement(label: "Files"))
        let bars = Samples.timeline(network: .seen(Samples.bars, of: .data, marks: [], total: nil))
        #expect(network(bars).value == "Most at once: 38 MB, at 9:14\(space)AM.")
    }

    @Test func `many marks are read up to a number, in time order, and then counted`() {
        let marks = (0 ..< 14).reversed().map { place in
            Timeline.Mark(notice: .new, time: Samples.time(9, 20 + place), spoken: "Mark \(place).")
        }
        let lane = Timeline.Network.seen([], of: .data, marks: marks, total: "14 services")
        let value = network(Samples.timeline(network: lane)).value
        #expect(value.hasPrefix("14 services. 9:20\(space)AM. Mark 0. 9:21\(space)AM. Mark 1."))
        #expect(value.hasSuffix("9:29\(space)AM. Mark 9. And 4 more."))
    }

    /// Marks, reads and the largest slice of a span that starts days before its end, each at 9:40 AM of another day.
    private func days(endsNow: Bool) -> Timeline {
        let times = [-3, -1, 0].map { Samples.time(9 + 24 * $0, 40) }
        return Timeline(
            span: Samples.time(9 - 24 * 4, 0) ... Samples.now, endsNow: endsNow, caption: "",
            commands: .seen([], total: ""),
            network: .seen(
                [Timeline.Bar(start: times[1], end: Samples.time(-14, 0), amount: .exact(1000))], of: .data,
                marks: times.map { Timeline.Mark(notice: .new, time: $0, spoken: "A mark.") }, total: "3 services"
            ),
            files: .seen([Timeline.Read(time: times[1], words: AgentWords(plain: "Read a file"))], total: "1 read")
        )
    }

    @Test func `what was on another day is read with its day, so two times alike are told apart`() {
        let running = days(endsNow: true)
        #expect(network(running).value == "3 services. Most at once: 1.0 KB, at 9:40\(space)AM, yesterday. "
            + "9:40\(space)AM, Nov 29. A mark. 9:40\(space)AM, yesterday. A mark. 9:40\(space)AM. A mark.")
        #expect(SessionSpoken.files(running, formatter: formatter).value
            == "1 read. 9:40\(space)AM, yesterday. Read a file.")
    }

    /// The page does not know what day it is once its span has ended, so it says a date and never "yesterday".
    @Test func `the days of a span that has ended are dates`() {
        let ended = days(endsNow: false)
        #expect(network(ended).value == "3 services. Most at once: 1.0 KB, at 9:40\(space)AM, Dec 1. "
            + "9:40\(space)AM, Nov 29. A mark. 9:40\(space)AM, Dec 1. A mark. 9:40\(space)AM. A mark.")
        let midnight = SessionAxis.Tick(middle: 0, time: Samples.time(0, 0), startsDay: true)
        #expect(SessionSpoken.label(midnight, in: ended, formatter: formatter) == "Dec 2")
    }

    // MARK: The scales

    private func scales(_ timeline: Timeline, width: CGFloat = 680) -> String? {
        SessionSpoken.scales(layout(timeline, width: width), of: timeline, formatter: formatter)
    }

    private static let quiet = Timeline.Network.seen([], of: .data, marks: [], total: "")

    @Test func `the line under the axis says what a line and the tallest bar stand for`() {
        #expect(scales(Samples.watched) == "Each line is up to 2 commands. The tallest bar is 38 MB.")
        #expect(scales(Samples.watched, width: 460) == "Each line is up to 5 commands. The tallest bar is 38 MB.")
        let few = Samples.timeline(
            commands: .seen([SessionTimelineLayoutTests.band(0, 20, .known(3))], total: "3 commands"),
            network: Self.quiet
        )
        #expect(scales(few) == "Each line is 1 command.")
    }

    /// Bars of connections beside bars of data look the same, so what they are is said before how many.
    @Test func `the line says that the bars are connections where they are`() {
        let timeline = { (tallest: Timeline.Bar.Amount) in
            Samples.timeline(
                commands: .seen([], total: ""),
                network: .seen([Samples.bar(14, tallest)], of: .connections, marks: [], total: "")
            )
        }
        #expect(scales(timeline(.exact(4))) == "Each bar is how many connections Sight saw. The tallest is 4.")
        #expect(scales(timeline(.atLeast(4)))
            == "Each bar is how many connections Sight saw. The tallest is at least 4.")
        #expect(scales(timeline(.exact(0))) == nil, "with no bar there is nothing to say of one")
    }

    /// On such a day nothing has an amount, so nothing is said of one after a time Sight did not look in.
    @Test func `bars of connections that are the least there were are counts, and never amounts`() {
        let bars = [Samples.bar(14, .exact(45)), Samples.bar(16, .atLeast(3))]
        let connections = Samples.timeline(
            commands: .seen([], total: ""), network: .seen(bars, of: .connections, marks: [], total: "")
        )
        #expect(scales(connections) == "Each bar is how many connections Sight saw. The tallest is 45. "
            + "Some counts are at least what is drawn.")
    }

    @Test func `at least and not known are said where they are so, and only there`() throws {
        let bot = try #require(Samples.bot.timeline)
        #expect(scales(bot) == "The tallest bar is at least 2.6 MB. Some amounts are at least what is drawn. "
            + "Where a figure isn't known, nothing is drawn.")
        let commands = Samples.timeline(
            commands: .seen([SessionTimelineLayoutTests.band(0, 20, .unknown(.notReported))], total: ""),
            network: Self.quiet
        )
        #expect(scales(commands) == "Where a figure isn't known, nothing is drawn.")
    }

    @Test func `with nothing drawn and nothing missing there is no line`() {
        #expect(scales(Samples.timeline(commands: .seen([], total: ""), network: Self.quiet)) == nil)
    }

    // MARK: Marks and the axis

    @Test func `a mark has a word, and several have a number too`() {
        let word = { (notice: ActivityLine.Notice, count: Int) in
            SessionSpoken.word(
                .init(notice: notice, count: count, middle: 0, isFlipped: false, row: 0), formatter: formatter
            )
        }
        #expect(ActivityLine.Notice.allCases.map { word($0, 1) } == ["New", "Held", "Stopped"])
        #expect(ActivityLine.Notice.allCases.map { word($0, 12) } == ["12 new", "12 held", "12 stopped"])
    }

    @Test func `the axis is in the system's time format, with now at its end while the session runs`() throws {
        let german = try SightFormatter(
            locale: Locale(identifier: "de_DE"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: #require(TimeZone(identifier: "UTC"))
        )
        let tick = SessionAxis.Tick(middle: 0, time: Samples.time(9, 20), startsDay: false)
        #expect(SessionSpoken.label(tick, in: Samples.watched, formatter: formatter) == "9:20\(space)AM")
        #expect(SessionSpoken.label(tick, in: Samples.watched, formatter: german) == "09:20")
        #expect(SessionSpoken.end(Samples.watched, formatter: formatter) == "10:02\(space)AM, now")
        let midnight = SessionAxis.Tick(middle: 0, time: Samples.time(0, 0), startsDay: true)
        #expect(SessionSpoken.label(midnight, in: Samples.watched, formatter: formatter) == "Today")
        let ended = Timeline(
            span: Samples.time(9, 12) ... Samples.now, endsNow: false, caption: "", commands: .seen([], total: ""),
            network: Self.quiet, files: .notWatched("")
        )
        #expect(SessionSpoken.end(ended, formatter: formatter) == "10:02\(space)AM")
    }

    @Test func `a read drawn alone says its own words, and several say how many`() {
        let other = Timeline.Read(time: Samples.now, words: AgentWords(plain: "Read your SSH keys"))
        let words = { (first: Int, count: Int) in
            String(SessionReadsView.words(
                .init(first: first, count: count, middle: 0, isFlipped: false, row: 0, room: 0),
                of: [Samples.read, other], formatter: formatter
            ).characters)
        }
        #expect(words(0, 1) == "Read your AWS credentials file")
        #expect(words(1, 1) == "Read your SSH keys", "its own, not the first's")
        #expect(words(0, 3) == "3 sensitive reads")
    }

    // MARK: The ledger

    @Test func `a row reads its category, its name, its status and its amount, on every row`() {
        #expect(SessionSpoken.row(Samples.rows[3], Samples.columns).label
            == "Package registries, PyPI, In scope, received 2.1 MB")
        #expect(SessionSpoken.row(Samples.filesDrop, Samples.columns).label
            == "Unrecognized, files.drop.example, Stopped by you, nothing was sent")
    }

    /// What no column says is not read either: each column alone, and none.
    @Test func `a row reads the columns its ledger has, and no other`() {
        func label(category: Bool = false, status: Bool = false, amount: Bool = false) -> String {
            let columns = AgentSessionLedger.Columns(category: category, status: status, amount: amount)
            return SessionSpoken.row(Samples.rows[3], columns).label
        }
        #expect(label() == "PyPI")
        #expect(label(category: true) == "Package registries, PyPI")
        #expect(label(status: true) == "PyPI, In scope")
        #expect(label(amount: true) == "PyPI, received 2.1 MB")
        let mac = Samples.rows[12]
        let none = AgentSessionLedger.Columns(category: false, status: false, amount: false)
        #expect(SessionSpoken.row(mac, none).label == "This Mac, this Mac only")
    }

    /// The category, the name and what goes with it are the destinations card's own words (`NetworkSamples`), drawn and
    /// read.
    @Test func `what stays on this Mac is told as on the destinations card`() throws {
        let row = try #require(Samples.rows.first { $0.group.kind == .thisMac })
        #expect(SessionSpoken.row(row, Samples.columns).label
            == "This Mac, This Mac, this Mac only, In scope, received 96 KB")
        let card = try #require(NetworkSamples.rows.first { $0.group.kind == .thisMac })
        #expect(row.group == card.group && row.name == card.title && row.detail == card.detail)
    }

    @Test func `a row is read from its plain readings, never from the text drawn`() {
        let cell = { (drawn: String, plain: String) in ActivityCellText(text: drawn, names: [], spoken: plain) }
        let row = AgentSessionRow(
            id: .init("row"), group: NetworkSamples.unrecognized, name: cell("drawn", "“plain name”"),
            content: .words, detail: cell("drawn too", "plain detail"), status: .new, statusText: "New", amount: "1 KB"
        )
        #expect(SessionSpoken.row(row, Samples.columns).label
            == "Unrecognized, “plain name”, plain detail, New, 1 KB")
    }
}
