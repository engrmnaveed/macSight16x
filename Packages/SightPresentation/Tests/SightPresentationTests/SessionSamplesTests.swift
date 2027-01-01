// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// The samples a session's page is drawn and read from, against the pages the app makes of the same sample day, so
/// that a picture or a pinned reading cannot show what the app does not say (views.md §14.8, §14.11).
@Suite(.hangCeiling)
@MainActor
struct SessionSamplesTests {
    typealias Day = SessionPageDay

    /// The page the app makes of Claude Code's session at 10:02, in the samples' formats.
    static func made(
        _ change: (AgentSessionReading) throws -> AgentSessionReading = { $0 }
    ) throws -> AgentSessionPageMaker {
        try Day.maker(change(Day.reading()), context: Day.samplesContext)
    }

    /// Every word a row has, in a column of its ledger or not, but for its place in the list.
    static func words(_ rows: [AgentSessionRow]) -> [String] {
        rows.map { "\(Day.row($0, SessionSamples.columns)) | \($0.content) | \($0.status) | \($0.group.kind)" }
    }

    // MARK: The header

    @Test func `the header's name, project and state are the ones the list gives, drawn and read`() async throws {
        let row = try #require(try await AgentsDay.list(AgentsDay.page()).agents.first)
        let header = SessionSamples.header
        #expect(header.name == row.name)
        #expect(header.project == row.project)
        #expect(header.state == row.state)
        // What VoiceOver reads is made of these, in the order drawn.
        let words = [row.name.spoken, "Agent", row.project?.spoken, row.state?.spoken].compactMap(\.self)
        #expect(SessionSpoken.header(header).label == words.joined(separator: ", "))
    }

    @Test func `the Agents list's samples give each agent's name, state and project as the list does`() async throws {
        let made = try await AgentsDay.list(AgentsDay.page()).agents
        let samples = [AgentsSamples.claudeCode, AgentsSamples.storefront, AgentsSamples.codex]
        #expect(samples.map(\.name) == made.map(\.name))
        #expect(samples.map(\.state) == made.map(\.state))
        #expect(samples.map(\.project) == made.map(\.project))
        #expect(samples.map(\.totals) == made.map(\.totals) && samples.map(\.sent) == made.map(\.sent))
    }

    /// The pictures of the list show the apps as the app says them: Cursor with its mark, and the rest under it.
    @Test func `the Agents list's samples of the apps are what the app makes of the day`() async throws {
        let made = try await AgentsDay.list(AgentsDay.page())
        let sample = AgentsSamples.list
        #expect(sample.status == made.status)
        let (marked, drawn) = try (#require(made.marked), #require(sample.marked))
        #expect(marked.apps.map(\.name) == drawn.apps.map(\.name) && marked.note == drawn.note)
        #expect(marked.apps.map(\.inside) == drawn.apps.map(\.inside))
        #expect(marked.apps.map(\.detail) == drawn.apps.map(\.detail))
        let (apps, drawnApps) = try (#require(made.others.first), #require(sample.others.first))
        #expect(apps.title == drawnApps.title && apps.summary == drawnApps.summary && apps.note == drawnApps.note)
        #expect(apps.entries.map(\.name) == drawnApps.entries.map(\.name))
        #expect(apps.entries.map(\.detail) == drawnApps.entries.map(\.detail))
    }

    // MARK: B7

    @Test func `the sample of B7 says what the app says of the day, but for the frame's own services`() throws {
        let made = try Self.made().page()
        let sample = SessionSamples.pageWatched
        #expect(sample.header == made.header && sample.summary == made.summary)
        #expect(sample.notice == made.notice && sample.notReadAgain == made.notReadAgain)
        let timeline = try #require(sample.timeline)
        let app = try #require(made.timeline)
        #expect(timeline.span == app.span && timeline.endsNow == app.endsNow && timeline.caption == app.caption)
        #expect(timeline.files == app.files)
        guard case let .seen(_, measure, marks, total) = timeline.network,
              case let .seen(_, appMeasure, appMarks, appTotal) = app.network,
              case let .seen(bands, commands) = timeline.commands,
              case let .seen(appBands, appCommands) = app.commands
        else {
            Issue.record("a lane is not watched")
            return
        }
        #expect(measure == appMeasure && total == appTotal && commands == appCommands)
        #expect(marks.map(\.notice) == appMarks.map(\.notice) && marks.map(\.spoken) == appMarks.map(\.spoken))
        // The sample's times are the frame's minutes.
        for (mark, appMark) in zip(marks, appMarks) {
            #expect(abs(mark.time.timeIntervalSince(appMark.time)) < 60, "\(mark.spoken)")
        }
        #expect(Self.sum(bands) == Self.sum(appBands))

        // The services the frame names and the knowledge base does not are hosts in the app (§14.9).
        let ledger = try #require(sample.ledger)
        let appLedger = try #require(made.ledger)
        #expect(ledger.title == appLedger.title && ledger.columns == appLedger.columns)
        #expect(ledger.caption == appLedger.caption && ledger.fold?.words == appLedger.fold?.words)
        #expect(ledger.fold?.rows.count == appLedger.fold?.rows.count && ledger.notes == appLedger.notes)
        let named = Self.words(ledger.rows)
        let appNamed = Self.words(appLedger.rows)
        #expect(ledger.rows.count == appLedger.rows.count)
        #expect(appNamed.filter { !named.contains($0) }.allSatisfy { $0.hasPrefix("Unrecognized | ") })
        #expect(appNamed.filter(named.contains).count == 7, "\(appNamed.filter(named.contains))")
    }

    private static func sum(_ bands: [AgentSessionTimeline.Band]) -> Int {
        bands.reduce(0) { sum, band in
            guard case let .known(count) = band.count else { return sum }
            return sum + count
        }
    }

    // MARK: What the frame does not draw

    @Test func `the page that could not be read again says what the app says a minute later`() throws {
        let made = try Self.made().page(standingAt: Day.now.addingTimeInterval(60))
        let sample = SessionSamples.notReadAgain
        #expect(sample.header == made.header && sample.notReadAgain == made.notReadAgain)
        #expect(sample.summary == made.summary && sample.notice == made.notice)
        #expect(sample.timeline?.caption == made.timeline?.caption)
        #expect(sample.timeline?.endsNow == made.timeline?.endsNow && sample.timeline?.span == made.timeline?.span)
    }

    /// The first release's page, whole: its rows, its bars and its stretches of commands too.
    @Test func `the page with no system extension is the one the app makes`() throws {
        let made = try Self.made { try $0.sampled() }.page()
        let sample = SessionSamples.sampled
        #expect(Day.lines(sample) == Day.lines(made))
        #expect(sample.header == made.header && sample.summary == made.summary && sample.notice == made.notice)
        #expect(sample.timeline == made.timeline)
        let ledger = try #require(sample.ledger)
        let appLedger = try #require(made.ledger)
        #expect(ledger.title == appLedger.title && ledger.columns == appLedger.columns)
        #expect(Self.words(ledger.rows) == Self.words(appLedger.rows))
        #expect(ledger.fold?.rows.count == appLedger.fold?.rows.count && ledger.notes == appLedger.notes)
    }

    /// Its state too: what the session did after 9:59 is not known, so nothing says that it is working.
    @Test func `the page read less far than now has the line and the state that the app gives such a day`() throws {
        let made = try Self.made { reading in
            reading.with(inputs: reading.inputs.filter { input in
                guard case .watermark = input else { return true }
                return false
            } + [.watermark(Watermark(
                connections: .known(AgentsDay.at(9, 59)), processes: .known(Day.now), now: Day.now
            ))])
        }.page()
        #expect(made.notice != nil && SessionSamples.behind.notice == made.notice)
        #expect(SessionSamples.behind.header == made.header)
        #expect(made.header.state.spoken == "Running for 50 min")
    }

    /// Two samples have figures no day of the sample data has. Their words are the app's for such figures.
    @Test func `the samples with figures of their own word them as the app does`() throws {
        func least<Value: Sendable & Equatable>(_ value: Value) throws -> Figure<Value> {
            try Figure(.known(value), coverage: .sampled)
        }
        let behind = try SessionSummary(
            subject: AgentsDay.session(named: "Claude Code").subject,
            services: least(3), newServices: least(0), sent: least(UInt64(1_100_000)),
            received: least(UInt64(22_300_000)), commands: Figure(exactly: 212)
        )
        try expect(SessionSamples.behind, says: behind)
        let bot = try SessionSummary(
            subject: AgentsDay.session(named: "OpenClaw").subject,
            services: least(2), newServices: least(0), addresses: least(1), sent: least(UInt64(0)),
            received: least(UInt64(4_800_000)), commands: Figure(notKnown: .notCovered), period: .today
        )
        try expect(SessionSamples.bot, says: bot)
        #expect(SessionSamples.bot.timeline?.caption == Sentence.timelineSpan(
            from: SessionSamples.time(0, 0), to: nil, now: Day.now, context: Day.samplesContext
        )?.text)
        #expect(SessionSamples.bot.timeline?.commands == .notWatched(Sentence.commandsNotWatched.text))
        #expect(SessionSamples.filesOff == Sentence.filesNotWatched.text)
    }

    /// The bot's sample has three slices in which something may have been missed, so its "at least" has the reason the
    /// app gives of such a day.
    @Test func `the bot's sample says why its figures are the least there were, as the app does`() throws {
        let gaps = try [(3, 10), (6, 0), (8, 30)].map { hour, minute in
            let start = AgentsDay.at(hour, minute)
            return try BurstGrouper.Input.gap(StreamGap(stream: .connections, gap: #require(ObservationGap(
                from: start, to: start.addingTimeInterval(600), reason: .fellBehind
            ))))
        }
        let whole = try Day.reading("OpenClaw")
        let others = whole.inputs.filter { input in
            guard case .watermark = input else { return false }
            return true
        }
        let made = try Day.maker(whole.with(inputs: gaps + others), context: Day.samplesContext).page()
        #expect(made.notice == "Sight may have missed connections 3 times in this session.")
        #expect(SessionSamples.bot.notice == made.notice)
    }

    private func expect(_ page: AgentSessionPage, says summary: SessionSummary) throws {
        let context = Day.samplesContext
        let sentence = Sentence.sessionSummary(summary, depth: .glance, context: context)
        #expect(page.summary?.spoken == sentence?.reading(.plain).text)
        #expect(page.summary == sentence.map(AgentSessionSummary.init))
        #expect(page.ledger?.caption == Sentence.sessionCaption(summary, context: context)?.text)
        guard case let .seen(_, _, _, total) = page.timeline?.network else {
            Issue.record("the lane is not watched")
            return
        }
        #expect(total == Sentence.sessionNetwork(summary, context: context)?.text)
    }
}
