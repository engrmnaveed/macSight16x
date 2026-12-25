// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What a row of Glance or of the Now view says of an agent or a bot (A3, B1, F1; the lead's rulings R2 and R6 on
/// M2-14).
struct ActiveRunRowTests {
    static let glance = "A3-Glance-calm.dc.html"
    static let window = "B1-Now-calm.dc.html"

    /// The row of a run, with a connection of it open to `place` when one is given, and one to `later` that was active
    /// after it. The times are the sample day's.
    static func row(
        _ run: AgentRun,
        talkingTo place: Destination? = nil,
        andThen later: Destination? = nil,
        in location: StatusSentence.Place = .glance,
        isOffline: Bool = false,
        readThrough: Date = SampleTime.now,
        totals: ServiceTotals? = nil
    ) throws -> ActiveRunRow {
        let connections = try [(place, 60.0), (later, 70.0)].compactMap { place, time in
            try place.map { place in
                try BurstGrouper.Input.connection(
                    Flow.record(subject: run.subject, destination: place, firstSeen: time)
                )
            }
        }
        let read = Watermark(connections: .known(readThrough), processes: .known(readThrough), now: SampleTime.now)
        let today = ActorsToday(
            connections + [.watermark(read)],
            dayStart: SampleTime.midnight,
            at: SampleTime.now
        )
        let runs = ActiveRuns(
            [ListedRun(run: run, totals: totals, tellApart: nil)],
            today: today,
            isOfLooks: false,
            isOffline: isOffline,
            now: SampleTime.now,
            in: location,
            context: AgentsWords.context
        )
        return try #require(runs.rows.first)
    }

    static func line(
        _ run: AgentRun,
        talkingTo place: Destination? = nil,
        in location: StatusSentence.Place = .glance,
        isOffline: Bool = false
    ) throws -> String? {
        try row(run, talkingTo: place, in: location, isOffline: isOffline).line?.text
    }

    // MARK: The line

    @Test func `an agent with a connection open now is talking to its place, as each frame says it`() throws {
        let run = try AgentsGoldenTests.claudeCode()
        let short = try #require(try Self.line(run, talkingTo: Agents.anthropic()))
        #expect(short == "Talking to Anthropic")
        #expect(try Frames.draws(short, in: Self.glance))
        let long = try #require(try Self.line(run, talkingTo: Agents.anthropic(), in: .window))
        #expect(long == "Talking to Anthropic.")
        #expect(try Frames.draws(long, in: Self.window))
    }

    /// The timeline's own words at 1× for a place (`Destination.sentencePhrase`), for every way a place is named.
    @Test func `a place reads as the timeline has it`() throws {
        let run = try AgentsGoldenTests.claudeCode()
        let subject = run.subject
        for place in try [
            Agents.anthropic(), Places.host("files.drop.example"), Places.address(.ipv4(203, 0, 113, 42)),
            Places.address(.ipv4(198, 51, 100, 10), .notCovered), Places.thisMac(5432), .notKept,
            Places.address(.ipv4(203, 0, 113, 42), claim: "api.anthropic.com"),
        ] {
            let open = try BurstGrouper.Input.connection(Flow.record(
                subject: subject, destination: place, firstSeen: 0, interval: nil
            ))
            let burst = try #require(BurstGrouper.group([open, Marks.watermark(100)]).first)
            let timeline = Sentence.connection(
                burst, at: Marks.watermark(at: 100), depth: .glance, context: AgentsWords.context
            )
            let line = try #require(try Self.line(run, talkingTo: place, in: .window))
            #expect(timeline?.text == "Claude Code is t" + line.dropFirst())
        }
    }

    /// In the Now view the length stands beside the project, "acme-api · 50 min", so its sentence has the state alone.
    /// It is the state there whether the length is known, is a part, or cannot be said.
    @Test func `a length is said once`() throws {
        let began = SampleTime.at(9, 12)
        for start in [AgentRun.Start.began(began), .seenSince(began), .began(SampleTime.now)] {
            for (activity, words) in [(AgentRun.Activity.working, "Working."), (.notCovered, "Running.")] {
                let run = try Agents.run(Agents.observed("agent-a"), start: start, activity: activity)
                #expect(try Self.line(run, in: .window) == words)
                let glance = try #require(try Self.line(run))
                let isSaid = glance.contains("50 min")
                #expect(isSaid == (start != .began(SampleTime.now)), "in Glance nothing else says it")
                #expect(try (Self.row(run, in: .window).length != nil) == isSaid)
                #expect(try Self.row(run).length == nil)
            }
        }
    }

    /// The list's own words, without how long an idle agent was active today, which Glance has no room for. An agent
    /// idle at 09:40 is not in the Now view.
    @Test func `an agent with none open says its state`() throws {
        let working = try AgentsGoldenTests.claudeCode()
        #expect(try Self.line(working) == "Working for 50 min")
        let running = try Agents.run(Agents.observed("agent-a"), activity: .notCovered)
        #expect(try Self.line(running) == "Running for 50 min")
        #expect(try Self.line(AgentsGoldenTests.codex()) == "Idle 22 min")
        let seenIdle = try Agents.run(
            Agents.observed("agent-a"),
            activity: .idle(since: SampleTime.at(9, 40), activeToday: Agents.exact(.seconds(600)))
        )
        #expect(try Self.line(seenIdle) == "Idle at least 22 min")
        let late = try Agents.run(Agents.observed("agent-a"), start: .seenSince(SampleTime.at(9, 12)))
        #expect(try Self.line(late) == "Working for at least 50 min")
        #expect(try Self.line(Agents.run(Agents.observed("agent-a"), start: .began(SampleTime.now))) == "Working")
    }

    /// The list says that it is idle, and a connection that is open and quiet is no talk. Only the list's own reading
    /// (`AgentGroup`) says who is idle: one it calls working is talking over the same connection.
    @Test func `an idle agent is idle, whatever connection it keeps open`() throws {
        let idle = try AgentsGoldenTests.codex()
        #expect(try Self.line(idle, talkingTo: Agents.anthropic()) == "Idle 22 min")
        #expect(try Self.line(idle, talkingTo: Places.thisMac(5432)) == "Idle 22 min")
        let working = try Agents.run(idle.subject, start: idle.start)
        #expect(AgentGroup(idle) == .idle && AgentGroup(working) == .working)
        #expect(try Self.line(working, talkingTo: Agents.anthropic()) == "Talking to Anthropic")
    }

    /// "Always on" stands beside a bot's name in the Now view, so its sentence there is who it is talking to, or none.
    @Test func `a bot is always on, and in the Now view says who it is talking to`() throws {
        let bot = try AgentsGoldenTests.openClaw()
        let telegram = try DestinationTests.service("telegram", "Telegram", host: nil, category: "communication")
        #expect(try Self.line(bot) == "Always on · 19 days")
        #expect(try Self.line(bot, talkingTo: telegram) == "Always on · 19 days")
        #expect(try Self.line(bot, talkingTo: telegram, in: .window) == "Talking to Telegram.")
        #expect(try Self.line(bot, in: .window) == nil)
    }

    /// F1, Offline: every row but an idle agent's, a bot's among them.
    @Test func `offline, every row waits for a connection but one that is idle`() throws {
        let frame = "F1-Glance-states.dc.html"
        for run in try [AgentsGoldenTests.claudeCode(), AgentsGoldenTests.openClaw()] {
            let line = try #require(try Self.line(run, talkingTo: Agents.anthropic(), isOffline: true))
            #expect(line == "Waiting for a connection")
            #expect(try Frames.draws(line, in: frame))
            #expect(try Self.line(run, in: .window, isOffline: true) == "Waiting for a connection.")
        }
        #expect(try Self.line(AgentsGoldenTests.codex(), isOffline: true) == "Idle 22 min")
        let cells = try CopyGuide.table(after: "**State sheets.**").filter { $0.first == "Glance (F1)" }
        #expect(cells.contains { $0.last?.hasSuffix("rows: Waiting for a connection") == true })
    }

    /// A connection inside this Mac, such as to a model that runs on it, needs no network: "Waiting for a connection"
    /// would not be so. One to anywhere else goes nowhere while the Mac is offline, however late it was active.
    @Test func `offline, one with a connection to this Mac is still talking to it`() throws {
        let run = try AgentsGoldenTests.claudeCode()
        let bot = try AgentsGoldenTests.openClaw()
        let here = Places.thisMac(5432)
        let words = try #require(try Self.line(run, talkingTo: here))
        #expect(words.hasSuffix(" on this Mac"))
        let row = try Self.row(
            run, talkingTo: here, andThen: Agents.anthropic(), isOffline: true, totals: Agents.totals(2, sent: 1)
        )
        #expect(row.line?.text == words)
        #expect(row.opens?.show.text == "Show what Claude Code is talking to", "as its line says")
        #expect(try Self.row(run, talkingTo: here, in: .window, isOffline: true).line?.text == words + ".")
        #expect(try Self.row(bot, talkingTo: here, isOffline: true).line?.text == "Always on · 19 days")
        #expect(try Self.row(bot, talkingTo: here, in: .window, isOffline: true).line?.text == words + ".")
        #expect(try Self.line(AgentsGoldenTests.codex(), talkingTo: here, isOffline: true) == "Idle 22 min")
        // Read less far than now, it may have closed: neither is said.
        let read = SampleTime.now.addingTimeInterval(-180)
        let behind = try Self.row(
            run, talkingTo: here, isOffline: true, readThrough: read, totals: Agents.totals(1, sent: 1)
        )
        #expect(behind.line?.text == "Working for 50 min")
        #expect(behind.opens?.show.text == "Show what Claude Code was talking to")
    }

    /// Two minutes are allowed (`CoveredTime.mostUnread`); past them a connection that was open may have closed.
    @Test func `with the connections read less far than now nobody is talking to anyone`() throws {
        let run = try AgentsGoldenTests.claudeCode()
        func line(_ minutes: Double, in place: StatusSentence.Place = .glance) throws -> String? {
            let read = SampleTime.now.addingTimeInterval(-60 * minutes)
            return try Self.row(run, talkingTo: Agents.anthropic(), in: place, readThrough: read).line?.text
        }
        #expect(try line(2) == "Talking to Anthropic")
        #expect(try line(3) == "Working for 50 min")
        #expect(try line(3, in: .window) == "Working.")
    }

    // MARK: Beside the name

    @Test func `in Glance an agent's project is beside its name, and nothing beside a bot's`() throws {
        let row = try Self.row(AgentsGoldenTests.claudeCode())
        #expect(row.name.text == "Claude Code")
        #expect(row.project?.reading(.styled).text == "acme-api")
        #expect(try Frames.draws("acme-api", in: Self.glance))
        #expect(row.project?.text == "“acme-api”", "alone in its cell, a plain reading quotes it (ruling F5 on M2-12)")
        #expect(try Self.row(AgentsGoldenTests.openClaw()).project == nil)
        let none = try Agents.run(Agents.observed("agent-a"), project: .none)
        #expect(try Self.row(none).project?.text == "No project")
    }

    /// The two are apart, so that the page can cut a project and never a length.
    @Test func `the Now view has how long beside the project, and a bot's state beside its name`() throws {
        func beside(_ run: AgentRun) throws -> [String?] {
            let row = try Self.row(run, in: .window)
            return [row.project?.reading(.styled).text, row.length?.text]
        }
        for (run, words) in try [
            (AgentsGoldenTests.claudeCode(), ["acme-api", "50 min"]),
            (AgentsGoldenTests.cursor(), ["storefront-web", "1 h 15 min"]),
            (AgentsGoldenTests.openClaw(), [nil, "Always on · 19 days"]),
        ] {
            #expect(try beside(run) == words)
            #expect(try Frames.draws(words.compactMap(\.self).joined(separator: " · "), in: Self.window))
        }
        let late = try Agents.run(Agents.observed("agent-a"), start: .seenSince(SampleTime.at(9, 12)))
        #expect(try beside(late) == ["acme-api", "at least 50 min"])
        #expect(try beside(Agents.run(Agents.observed("agent-a"), start: .began(SampleTime.now))) == ["acme-api", nil])
        let nowhere = try Agents.run(Agents.observed("agent-a"), project: .notKnown)
        #expect(try beside(nowhere) == ["Project not known", "50 min"])
    }

    /// A page draws a length whole whatever else has to give way, so nobody but Sight may choose a word of it.
    @Test func `no name stands in how long an agent has run`() throws {
        for run in try [
            Agents.run(Agents.observed("agent-a")), AgentsGoldenTests.claudeCode(), AgentsGoldenTests.openClaw(),
        ] {
            let length = try #require(try Self.row(run, in: .window).length)
            #expect(SentenceReading.Kind.allCases.allSatisfy { length.reading($0).names.isEmpty })
        }
    }

    // MARK: What it reached

    @Test func `the Now view counts what each reached, of today where the session is older`() throws {
        func places(_ totals: ServiceTotals?, in place: StatusSentence.Place = .window) throws -> String? {
            try Self.row(AgentsGoldenTests.claudeCode(), in: place, totals: totals).places?.text
        }
        let many = try places(Agents.totals(14, new: 2, sent: 100))
        #expect(many == "14 services, 2 new")
        #expect(try Frames.draws(#require(many), in: Self.window))
        #expect(try places(Agents.totals(6, sent: 100)) == "6 services")
        #expect(try Frames.draws("6 services", in: Self.window))
        let todays = try ServiceTotals(
            services: Agents.atLeast(9), newServices: Agents.exact(0), sent: Agents.exact(100), isTodaysPart: true
        )
        #expect(try places(todays) == "Today: at least 9 services")
        #expect(try places(nil) == nil)
        #expect(try places(Agents.totals(6, sent: 100), in: .glance) == nil, "Glance says them in the open row")
    }

    // MARK: Names

    /// An observed name goes through the name rules, in the row and in what VoiceOver hears of its button.
    @Test func `a name that reads as another's, or not at all, is said as such`() throws {
        let totals = try Agents.totals(1, sent: 1)
        let imitator = try Self.row(Agents.run(Agents.observed("You")), totals: totals)
        #expect(imitator.name.text == "A program named You")
        #expect(imitator.opens?.show.text == "Show what a program named You is talking to")
        let hidden = try Self.row(Agents.run(Agents.observed("\u{202E}")), totals: totals)
        #expect(hidden.name.text == "A program with no readable name")
        #expect(hidden.opens?.show.text == "Show what a program with no readable name is talking to")
    }

    @Test func `a row prints nothing of what it holds`() throws {
        let row = try Self.row(AgentsGoldenTests.claudeCode(), talkingTo: Agents.anthropic())
        #expect(String(describing: row) == ActiveRunRow.placeholder)
        #expect(String(reflecting: row) == ActiveRunRow.placeholder)
        #expect(Mirror(reflecting: row).children.isEmpty)
    }
}
